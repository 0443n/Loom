use super::*;
use gpu::GpuTexture;

fn transform(p: &[u8]) -> Transform {
    let [a, b, c, d, x, y] = floats(p, 0);
    Transform::from_row(a, b, c, d, x, y)
}

fn map(bounds: Rect, m: Transform) -> Rect {
    tiny_skia::Rect::from_xywh(
        bounds.left().0,
        bounds.top().0,
        bounds.size.width.0,
        bounds.size.height.0,
    )
    .and_then(|r| r.transform(m))
    .map(|r| rect(r.left(), r.top(), r.width(), r.height()))
    .unwrap_or_default()
}

fn cover(bounds: Rect) -> Rect {
    if bounds.is_empty() {
        return Rect::default();
    }
    let x = bounds.left().0.floor();
    let y = bounds.top().0.floor();
    rect(
        x,
        y,
        bounds.right().0.ceil() - x,
        bounds.bottom().0.ceil() - y,
    )
}

fn extent(area: Rect) -> (u32, u32) {
    (area.size.width.0 as u32, area.size.height.0 as u32)
}

fn path_bounds(item: &Record) -> Rect {
    let p = item.p;
    let margin = if word(p, 16) == 1 {
        scalar(p, 24).abs() * scalar(p, 40).max(1.)
    } else {
        0.
    };
    let mut bounds = Rect::default();
    for cmd in item.path.as_ref().unwrap().as_chunks::<28>().0 {
        let n = match word(cmd, 0) {
            0 | 1 => 1,
            2 => 2,
            3 => 3,
            _ => 0,
        };
        for j in 0..n {
            let [x, y] = floats(cmd, 4 + 8 * j);
            bounds = bounds.join(&rect(x - 1., y - 1., 2., 2.));
        }
    }
    bounds.dilate(Px(margin))
}

fn measure(items: &[Record], range: Range<usize>, m: Transform) -> Rect {
    let mut total = Rect::default();
    let mut i = range.start;
    while i < range.end {
        let item = &items[i];
        let p = item.p;
        let children = i + 1..item.end;
        let area = match item.op {
            6 => map(path_bounds(item), m),
            9 => measure(items, children, m),
            11 => measure(items, children, m.pre_concat(transform(p))),
            66 => measure(items, i + 1..item.split, m).intersect(&measure(
                items,
                item.split + 1..item.end,
                m,
            )),
            _ => {
                let [x, y, w, h] = floats(p, if item.op == 5 { 16 } else { 0 });
                let mut r = rect(x, y, w, h);
                if item.op == 3 && word(p, 60) & 255 != 0 {
                    let [dx, dy, blur, spread] = floats(p, 44);
                    r = r.join(&(r + point(Px(dx), Px(dy))).dilate(Px(spread + 3. * blur.max(0.))));
                }
                map(r, m)
            }
        };
        total = total.join(&area);
        i = item.end + 1;
    }
    total
}

fn apply(m: Transform, x: f32, y: f32) -> [f32; 2] {
    [m.sx * x + m.kx * y + m.tx, m.ky * x + m.sy * y + m.ty]
}

impl Painter<'_, '_> {
    /// Renders children into a private texture on the GPU. The command buffer
    /// is committed to the queue that later draws the frame, so the frame sees
    /// the finished texture without the CPU waiting for it.
    fn raster(&mut self, range: Range<usize>, area: Rect, m: Transform) -> Result<GpuTexture> {
        let (w, h) = extent(area);
        let size = dimensions(w, h)?;
        let state = State {
            matrix: m.post_translate(-area.left().0, -area.top().0),
            clip: rect(0., 0., w as f32, h as f32),
            alpha: 1.,
            rounded: None,
        };
        let mut scene = Scene::default();
        self.draw(&mut scene, state, range)?;
        scene.finish();
        self.cache.rasters += 1;
        let previous = self.renderer.take_scene_texture();
        self.renderer.set_scene_texture(self.cache.take((w, h)));
        let result = self.renderer.render_scene(&scene, size);
        let texture = self.renderer.take_scene_texture();
        self.renderer.set_scene_texture(previous);
        result?;
        texture.context("missing offscreen target")
    }

    fn isolate(&mut self, scene: &mut Scene, state: State, i: usize) -> Result<()> {
        let item = &self.items[i];
        let mut children = i + 1..item.end;
        let mut m = state.matrix;
        let mut projection = Transform::identity();
        if item.op == 11 {
            let scale = m.sx.hypot(m.ky).max(m.sy.hypot(m.kx));
            projection = m.pre_scale(1. / scale, 1. / scale);
            m = Transform::from_scale(scale, scale);
        }
        let Some(inverse) = projection.invert() else {
            return Ok(());
        };
        let mut bounds = measure(
            self.items,
            i + 1..if item.op == 66 { item.split } else { item.end },
            m,
        );
        if item.op == 66 {
            children.start = item.split + 1;
            bounds = bounds.intersect(&measure(self.items, children.clone(), m));
        }
        let source = cover(bounds.intersect(&map(state.clip, inverse)));
        let dest = cover(map(source, projection).intersect(&state.clip));
        if source.is_empty() || dest.is_empty() {
            return Ok(());
        }
        let size = extent(source);
        // The texture depends on the children, scale, subpixel offset and
        // source rectangle. Projection, opacity and clip corners are applied
        // when compositing, so rotating or fading a group reuses its texture.
        let key = if item.op == 11 {
            cache::source_key(&self.items[children.clone()], m.sx, source)
        } else {
            cache::key(
                &self.items[i..=item.end],
                &[
                    m.sx,
                    m.sy,
                    m.tx - source.left().0,
                    m.ty - source.top().0,
                    source.size.width.0,
                    source.size.height.0,
                ],
            )
        };
        let (content, mask) = match self.cache.layer(&key) {
            Some(layer) => (layer.content.clone(), layer.mask.clone()),
            None => {
                let content = self.raster(children, source, m)?;
                let mask = if item.op == 66 {
                    Some(self.raster(i + 1..item.split, source, m)?)
                } else {
                    None
                };
                self.cache
                    .store_layer(key, size, content.clone(), mask.clone());
                (content, mask)
            }
        };
        let (l, t, r, b) = (
            source.left().0,
            source.top().0,
            source.right().0,
            source.bottom().0,
        );
        gpu::layer(
            self.renderer,
            scene,
            state,
            gpu::Layer {
                content: &content,
                mask: mask.as_ref(),
                corners: [
                    apply(projection, l, t),
                    apply(projection, r, t),
                    apply(projection, r, b),
                    apply(projection, l, b),
                ],
                bounds: dest,
                opacity: state.alpha,
                rounded: (item.op == 7).then(|| state.shape(item.p)),
            },
        )
    }

    pub(super) fn group(&mut self, scene: &mut Scene, mut state: State, i: usize) -> Result<()> {
        let item = &self.items[i];
        let children = i + 1..item.end;
        if children.is_empty() {
            return Ok(());
        }
        let single = &self.items[i + 1];
        let simple = children.len() == 1
            && match single.op {
                3 => word(single.p, 60) & 255 == 0,
                4 | 5 | 64 | 65 => true,
                _ => false,
            };
        match item.op {
            7 => {
                let (bounds, radii) = state.shape(item.p);
                state = state.with_content_mask(bounds);
                if radii != Radii::default() {
                    if simple
                        && state
                            .shape(&single.p[if single.op == 5 { 16 } else { 0 }..])
                            .0
                            == bounds
                    {
                        state.rounded = Some((bounds, radii));
                    } else {
                        return self.isolate(scene, state, i);
                    }
                }
            }
            9 => {
                let opacity = scalar(item.p, 0).clamp(0., 1.);
                state.alpha *= opacity;
                if opacity > 0. && opacity < 1. && !simple {
                    return self.isolate(scene, state, i);
                }
            }
            11 => {
                let m = state.matrix.pre_concat(transform(item.p));
                ensure!(m.is_finite(), "invalid matrix");
                if m.invert().is_none() {
                    return Ok(());
                }
                state.matrix = m;
                let nonuniform = (m.sx - m.sy).abs() > 1e-5 * m.sx.abs().max(m.sy.abs());
                if (m.kx != 0. || m.ky != 0. || m.sx <= 0. || m.sy <= 0. || nonuniform)
                    && !(children.len() == 1 && single.op == 6)
                {
                    return self.isolate(scene, state, i);
                }
            }
            66 => return self.isolate(scene, state, i),
            _ => bail!("unexpected group"),
        }
        self.draw(scene, state, children)
    }
}
