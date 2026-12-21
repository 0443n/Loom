use super::*;

#[derive(Default)]
pub(in crate::v2) struct Cache {
    // Premultiplied sources for affine warps. Discard unused entries each frame.
    sources: HashMap<Vec<u8>, (Rc<Vec<u8>>, bool)>,
    source_bytes: usize,
    #[cfg(has_effects)]
    gradient_key: Vec<u8>,
    tiles: HashMap<Vec<u8>, (Rc<Texture>, bool)>,
    pub(super) retained: Vec<Rc<Texture>>,
}

impl Cache {
    #[cfg(test)]
    pub(in crate::v2) fn tile_count(&self) -> usize {
        self.tiles.len()
    }

    #[cfg(test)]
    pub(in crate::v2) fn source_count(&self) -> usize {
        self.sources.len()
    }

    pub(in crate::v2) fn begin(&mut self, reset: bool) {
        self.retained.clear();
        if reset {
            self.tiles.clear();
            self.sources.clear();
            self.source_bytes = 0;
        }
        for (_, used) in self.sources.values_mut() {
            *used = false;
        }
        for (_, used) in self.tiles.values_mut() {
            *used = false;
        }
    }

    pub(super) fn finish(&mut self) {
        self.sources.retain(|key, (pixels, used)| {
            if !*used {
                self.source_bytes -= key.capacity() + pixels.capacity();
            }
            *used
        });
        self.tiles.retain(|_, (_, used)| *used);
    }

    pub(super) fn source(&mut self, key: &[u8]) -> Option<Rc<Vec<u8>>> {
        let (pixels, used) = self.sources.get_mut(key)?;
        *used = true;
        Some(pixels.clone())
    }

    pub(super) fn store_source(&mut self, key: Vec<u8>, pixels: Rc<Vec<u8>>) {
        let bytes = key.capacity() + pixels.capacity();
        if self.source_bytes + bytes <= 16 * 1024 * 1024 {
            self.source_bytes += bytes;
            self.sources.insert(key, (pixels, true));
        }
    }

    #[cfg(has_effects)]
    pub(super) fn gradient(
        &mut self,
        renderer: &MetalRenderer,
        item: &Record,
        w: u32,
        h: u32,
    ) -> Result<AtlasTile> {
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
            return Ok(tex.tile);
        }
        let data = crate::effects::gradient(item.op, item.p, w, h).context("gradient failed")?;
        let tex = Texture::rgba(renderer, w, h, w as usize * 4, &data)?;
        let tile = tex.tile;
        self.tiles.insert(key.clone(), (tex, true));
        Ok(tile)
    }

    pub(super) fn get(&mut self, key: &[u8]) -> Option<AtlasTile> {
        let (tex, used) = self.tiles.get_mut(key)?;
        *used = true;
        Some(tex.tile)
    }

    pub(super) fn insert(&mut self, key: Vec<u8>, tex: Rc<Texture>) {
        if let Some((old, _)) = self.tiles.insert(key, (tex, true)) {
            self.retained.push(old)
        }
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

#[test]
fn source_budget_is_reclaimed_after_eviction() {
    let mut cache = Cache::default();
    let pixels = Rc::new(Vec::with_capacity(9 * 1024 * 1024));
    cache.store_source(vec![1], pixels.clone());
    cache.store_source(vec![2], pixels.clone());
    assert!(cache.source(&[1]).is_some());
    assert!(cache.source(&[2]).is_none());
    cache.begin(false);
    cache.finish();
    assert_eq!(cache.source_bytes, 0);
    cache.store_source(vec![2], pixels);
    assert!(cache.source(&[2]).is_some());
    cache.begin(true);
    assert_eq!(cache.source_bytes, 0);
    assert!(cache.sources.is_empty());
}
