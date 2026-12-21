use super::*;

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

fn apply_corners(pixels: &mut [u8], area: Rect, bounds: Rect, r: Radii) {
    let stride = area.size.width.0 as usize;
    let x = bounds.left().0 - area.left().0;
    let y = bounds.top().0 - area.top().0;
    let right = bounds.right().0 - area.left().0;
    let bottom = bounds.bottom().0 - area.top().0;
    for (x, y, sign_x, sign_y, radius) in [
        (x, y, 1., 1., r.top_left.0),
        (right, y, -1., 1., r.top_right.0),
        (right, bottom, -1., -1., r.bottom_right.0),
        (x, bottom, 1., -1., r.bottom_left.0),
    ] {
        if radius <= 0. {
            continue;
        }
        let (cx, cy) = (x + sign_x * radius, y + sign_y * radius);
        let x0 = x.min(cx).floor() as usize;
        let y0 = y.min(cy).floor() as usize;
        let x1 = (x.max(cx).ceil() as usize).min(stride);
        let y1 = (y.max(cy).ceil() as usize).min(area.size.height.0 as usize);
        for j in y0..y1 {
            for i in x0..x1 {
                let distance = (i as f32 + 0.5 - cx).hypot(j as f32 + 0.5 - cy);
                let alpha = &mut pixels[(j * stride + i) * 4 + 3];
                *alpha = (*alpha as f32 * (radius + 0.5 - distance).clamp(0., 1.)).round() as u8;
            }
        }
    }
}

fn premultiply(bgra: &mut [u8]) {
    for px in bgra.as_chunks_mut::<4>().0 {
        let a = px[3] as u16;
        for c in &mut px[..3] {
            *c = ((*c as u16 * a + 127) / 255) as u8;
        }
    }
}

fn warp(bgra: &[u8], source: Rect, dest: Rect, m: Transform) -> Result<Vec<u8>> {
    let (w, h) = extent(dest);
    dimensions(w, h)?;
    let (sw, sh) = extent(source);
    let input = tiny_skia::PixmapRef::from_bytes(bgra, sw, sh).context("invalid intermediate")?;
    let mut output = tiny_skia::Pixmap::new(w, h).context("invalid warp")?;
    let paint = tiny_skia::PixmapPaint {
        quality: tiny_skia::FilterQuality::Bilinear,
        ..Default::default()
    };
    output.draw_pixmap(
        0,
        0,
        input,
        &paint,
        m.pre_translate(source.left().0, source.top().0)
            .post_translate(-dest.left().0, -dest.top().0),
        None,
    );
    Ok(gpui::BgraImage::from_premultiplied_bgra(w, h, output.take())?.into_bytes())
}

impl Painter<'_, '_> {
    fn raster(&mut self, range: Range<usize>, area: Rect, m: Transform) -> Result<Vec<u8>> {
        let (w, h) = extent(area);
        let size = dimensions(w, h)?;
        let state = State {
            matrix: m.post_translate(-area.left().0, -area.top().0),
            clip: rect(0., 0., w as f32, h as f32),
            alpha: 1.,
            rounded: None,
        };
        let mut scene = Scene::default();
        let checkpoint = self.cache.retained.len();
        self.draw(&mut scene, state, range)?;
        scene.finish();
        let pixels = self.renderer.render_scene_to_image(&scene, size)?;
        self.cache.retained.truncate(checkpoint);
        Ok(pixels.into_bytes())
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
        let (w, h) = extent(dest);
        let radii = if item.op == 7 && state.shape(item.p).0 == dest {
            state.shape(item.p).1
        } else {
            Radii::default()
        };
        let key = cache::key(
            &self.items[i..=item.end],
            &[
                m.sx,
                m.sy,
                m.tx - source.left().0,
                m.ty - source.top().0,
                source.size.width.0,
                source.size.height.0,
                projection.sx,
                projection.ky,
                projection.kx,
                projection.sy,
                projection.tx - dest.left().0 + source.left().0,
                projection.ty - dest.top().0 + source.top().0,
                w as f32,
                h as f32,
            ],
        );
        if let Some(tile) = self.cache.get(&key) {
            state.sprite(scene, tile, dest, radii, 1.);
            return Ok(());
        }
        // The warp depends on the projection, but its offscreen render only
        // depends on the children, scale and clipped source rectangle.
        let mut pixels = if item.op == 11 {
            let source_key = cache::source_key(&self.items[children.clone()], m.sx, source);
            let input = if let Some(input) = self.cache.source(&source_key) {
                input
            } else {
                let mut pixels = self.raster(children, source, m)?;
                premultiply(&mut pixels);
                let input = Rc::new(pixels);
                self.cache.store_source(source_key, input.clone());
                input
            };
            warp(&input, source, dest, projection)?
        } else {
            self.raster(children, source, m)?
        };
        match item.op {
            7 if radii == Radii::default() => {
                let (clip, corners) = state.shape(item.p);
                apply_corners(&mut pixels, dest, clip, corners);
            }
            66 => {
                let mask = self.raster(i + 1..item.split, source, m)?;
                for (a, b) in pixels[3..]
                    .iter_mut()
                    .step_by(4)
                    .zip(mask[3..].iter().step_by(4))
                {
                    *a = ((*a as u16 * *b as u16 + 127) / 255) as u8;
                }
            }
            _ => {}
        }
        let texture = Texture::upload(self.renderer, w, h, pixels)?;
        state.sprite(scene, texture.tile, dest, radii, 1.);
        self.cache.insert(key, texture);
        Ok(())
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
