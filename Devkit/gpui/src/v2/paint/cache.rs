use super::*;
use gpu::GpuTexture;

// Offscreen layers are kept while they are drawn every frame, and evicted
// targets are recycled by size so steady animation allocates no textures.
pub(super) struct Layer {
    pub content: GpuTexture,
    pub mask: Option<GpuTexture>,
    size: (u32, u32),
    used: bool,
}

#[derive(Default)]
pub(in crate::v2) struct Cache {
    layers: HashMap<Vec<u8>, Layer>,
    layer_bytes: usize,
    pool: HashMap<(u32, u32), Vec<GpuTexture>>,
    pool_bytes: usize,
    // Uncached targets drawn this frame return to the pool when it ends.
    transient: Vec<Layer>,
    #[cfg(has_effects)]
    gradient_key: Vec<u8>,
    pub(super) uniforms: Vec<f32>,
    // Uncached gradients by the frame they first appeared in and their last.
    fresh: HashMap<Vec<u8>, (u64, u64)>,
    frame: u64,
    raster_budget: usize,
    /// Offscreen renders since creation, for tests.
    pub(in crate::v2) rasters: usize,
    tiles: HashMap<Vec<u8>, (Rc<Texture>, bool)>,
    // Built paths by their commands, style, transform and clip. Entries own
    // their commands, so the address in a key cannot be reused while cached.
    #[cfg(has_paths)]
    paths: HashMap<Vec<u8>, (Rc<[u8]>, Option<gpui::PaintedPath>, bool)>,
    #[cfg(has_paths)]
    path_key: Vec<u8>,
    pub(super) retained: Vec<Rc<Texture>>,
}

// Pixels of new gradient bitmaps per frame, and the largest one cached.
const RASTER_BUDGET: usize = 256 * 1024;
const MAX_GRADIENT_PIXELS: usize = 256 * 256;
const LAYER_BUDGET: usize = 256 * 1024 * 1024;
const POOL_BUDGET: usize = 64 * 1024 * 1024;

fn texture_bytes((w, h): (u32, u32)) -> usize {
    w as usize * h as usize * 4
}

impl Cache {
    #[cfg(test)]
    pub(in crate::v2) fn tile_count(&self) -> usize {
        self.tiles.len()
    }

    #[cfg(test)]
    pub(in crate::v2) fn layer_count(&self) -> usize {
        self.layers.len()
    }

    pub(in crate::v2) fn begin(&mut self, reset: bool) {
        self.retained.clear();
        if reset {
            self.tiles.clear();
            self.fresh.clear();
            for (_, layer) in std::mem::take(&mut self.layers) {
                self.recycle(layer);
            }
            self.layer_bytes = 0;
        }
        for layer in self.layers.values_mut() {
            layer.used = false;
        }
        for (_, used) in self.tiles.values_mut() {
            *used = false;
        }
        self.frame += 1;
        self.raster_budget = RASTER_BUDGET;
    }

    pub(super) fn finish(&mut self) {
        let unused: Vec<_> = self
            .layers
            .iter()
            .filter(|(_, layer)| !layer.used)
            .map(|(key, _)| key.clone())
            .collect();
        for key in unused {
            let layer = self.layers.remove(&key).unwrap();
            self.recycle(layer);
        }
        for layer in std::mem::take(&mut self.transient) {
            for texture in [Some(layer.content), layer.mask].into_iter().flatten() {
                self.give(layer.size, texture);
            }
        }
        self.tiles.retain(|_, (_, used)| *used);
        #[cfg(has_paths)]
        self.paths.retain(|_, (_, _, used)| std::mem::take(used));
        let frame = self.frame;
        self.fresh.retain(|_, (_, last)| *last == frame);
    }

    fn layer_size(layer: &Layer) -> usize {
        texture_bytes(layer.size) * (1 + layer.mask.is_some() as usize)
    }

    fn recycle(&mut self, layer: Layer) {
        self.layer_bytes -= Self::layer_size(&layer);
        for texture in [Some(layer.content), layer.mask].into_iter().flatten() {
            self.give(layer.size, texture);
        }
    }

    /// Returns a render target to the pool once nothing draws it any more.
    pub(super) fn give(&mut self, size: (u32, u32), texture: GpuTexture) {
        let bytes = texture_bytes(size);
        if self.pool_bytes + bytes <= POOL_BUDGET {
            self.pool_bytes += bytes;
            self.pool.entry(size).or_default().push(texture);
        }
    }

    pub(super) fn take(&mut self, size: (u32, u32)) -> Option<GpuTexture> {
        let texture = self.pool.get_mut(&size)?.pop()?;
        self.pool_bytes -= texture_bytes(size);
        Some(texture)
    }

    pub(super) fn layer(&mut self, key: &[u8]) -> Option<&Layer> {
        let layer = self.layers.get_mut(key)?;
        layer.used = true;
        Some(layer)
    }

    /// Keeps a layer for later frames if it fits the budget, and otherwise
    /// until the end of this frame.
    pub(super) fn store_layer(
        &mut self,
        key: Vec<u8>,
        size: (u32, u32),
        content: GpuTexture,
        mask: Option<GpuTexture>,
    ) {
        let layer = Layer {
            content,
            mask,
            size,
            used: true,
        };
        let bytes = Self::layer_size(&layer);
        if self.layer_bytes + bytes > LAYER_BUDGET {
            self.transient.push(layer);
            return;
        }
        self.layer_bytes += bytes;
        if let Some(old) = self.layers.insert(key, layer) {
            self.transient.push(old);
            self.layer_bytes -= Self::layer_size(self.transient.last().unwrap());
        }
    }

    /// Returns the tiles of a path, built again only when its commands,
    /// style, transform or clip change.
    #[cfg(has_paths)]
    pub(super) fn path(&mut self, item: &Record, state: State) -> Result<Option<gpui::PaintedPath>> {
        let commands = item.path.as_ref().unwrap();
        let m = state.matrix;
        let affine = [m.sx, m.ky, m.kx, m.sy, m.tx, m.ty];
        let mask = state.mask();
        let key = &mut self.path_key;
        key.clear();
        key.extend((Rc::as_ptr(commands) as *const u8 as usize).to_le_bytes());
        key.extend((commands.len() as u64).to_le_bytes());
        let clip = mask.bounds;
        for v in affine.into_iter().chain([
            clip.origin.x.0,
            clip.origin.y.0,
            clip.size.width.0,
            clip.size.height.0,
        ]) {
            key.extend(v.to_le_bytes());
        }
        key.extend_from_slice(&item.p[16..]);
        if let Some((_, path, used)) = self.paths.get_mut(key.as_slice()) {
            *used = true;
            return Ok(path.clone());
        }
        let path = crate::paths::build(commands, &item.p[16..], affine, mask)
            .context("path paint failed")?;
        self.paths
            .insert(key.clone(), (commands.clone(), path.clone(), true));
        Ok(path)
    }

    /// Returns a cached bitmap for a gradient that has kept its parameters
    /// since the previous frame, rasterizing it within this frame's budget.
    /// Changing gradients return None and are drawn by a shader instead.
    #[cfg(has_effects)]
    pub(super) fn gradient(
        &mut self,
        renderer: &MetalRenderer,
        item: &Record,
        w: u32,
        h: u32,
        force: bool,
    ) -> Result<Option<AtlasTile>> {
        // Only the output resolution and normalized gradient affect the bitmap.
        // Bounds and corner radii are applied by the sprite shader.
        let key = &mut self.gradient_key;
        key.clear();
        for value in [item.op, w, h] {
            key.extend(value.to_le_bytes());
        }
        key.extend_from_slice(&item.p[32..]);
        if let Some((tex, used)) = self.tiles.get_mut(key.as_slice()) {
            *used = true;
            return Ok(Some(tex.tile));
        }
        let pixels = w as usize * h as usize;
        let frame = self.frame;
        let stable = self
            .fresh
            .get(key.as_slice())
            .is_some_and(|(first, _)| *first < frame);
        if !force && !(stable && pixels <= MAX_GRADIENT_PIXELS && pixels <= self.raster_budget) {
            match self.fresh.get_mut(key.as_slice()) {
                Some((_, last)) => *last = frame,
                None => {
                    self.fresh.insert(key.clone(), (frame, frame));
                }
            }
            return Ok(None);
        }
        self.raster_budget = self.raster_budget.saturating_sub(pixels);
        self.fresh.remove(key.as_slice());
        let data = crate::effects::gradient(item.op, item.p, w, h).context("gradient failed")?;
        let tex = Texture::rgba(renderer, w, h, w as usize * 4, &data)?;
        let tile = tex.tile;
        self.tiles.insert(key.clone(), (tex, true));
        Ok(Some(tile))
    }
}

pub(super) fn key(items: &[Record], parameters: &[f32]) -> Vec<u8> {
    records_key(items, parameters, true)
}

pub(super) fn source_key(items: &[Record], scale: f32, source: Rect) -> Vec<u8> {
    records_key(
        items,
        &[
            scale,
            source.left().0,
            source.top().0,
            source.size.width.0,
            source.size.height.0,
        ],
        false,
    )
}

fn records_key(items: &[Record], parameters: &[f32], skip_outer_alpha: bool) -> Vec<u8> {
    // Group keys share the atlas map with opcodes 64 and 65.
    let mut out = vec![0];
    for v in parameters {
        out.extend(v.to_le_bytes())
    }
    for (i, item) in items.iter().enumerate() {
        out.extend(item.op.to_le_bytes());
        if skip_outer_alpha && i == 0 && item.op == 9 {
            continue;
        }
        out.extend((item.p.len() as u32).to_le_bytes());
        out.extend(item.p);
    }
    out
}

