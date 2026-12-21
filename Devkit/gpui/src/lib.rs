#![forbid(unsafe_code)]
use gpui::{
    Bounds, ContentMask, DevicePixels, LineCap, LineJoin, PaintedPath, PathBuilder, PathStyle,
    Scene, StrokeOptions, linear_color_stop, linear_gradient, point, px, rgba, size,
};
use gpui_renderer_metal::MetalRenderer;
use safer_ffi::prelude::*;
use std::{
    f32::consts::PI,
    sync::{
        OnceLock,
        mpsc::{SyncSender, sync_channel},
    },
    time::Duration,
};

type Job = Box<dyn FnOnce(&mut MetalRenderer) + Send>;

fn worker() -> &'static SyncSender<Job> {
    static CHANNEL: OnceLock<SyncSender<Job>> = OnceLock::new();
    CHANNEL.get_or_init(|| {
        let (send, receive) = sync_channel::<Job>(0);
        std::thread::spawn(move || {
            while let Ok(first) = receive.recv() {
                let mut renderer = match MetalRenderer::new_headless(Default::default()) {
                    Ok(renderer) => renderer,
                    Err(e) => {
                        eprintln!("Loom GPUI Metal: {e}");
                        continue;
                    }
                };
                renderer.update_transparency(true);
                first(&mut renderer);
                while let Ok(next) = receive.recv_timeout(Duration::from_millis(200)) {
                    next(&mut renderer);
                }
            }
        });
        send
    })
}

#[ffi_export]
pub fn loom_gpui_v1(
    side: u32,
    radius: f32,
    width: f32,
    top: u32,
    bottom: u32,
    count: u32,
    angle: extern "C" fn(u32) -> f32,
    pixel: extern "C" fn(u32, u32),
) -> bool {
    std::panic::catch_unwind(|| {
        let edge = side as f32;
        if !(1..=1024).contains(&side)
            || count > 128
            || !(0.0..=edge).contains(&radius)
            || !(0.0..=edge).contains(&width)
        {
            return false;
        }
        if width == 0. || radius == 0. {
            return true;
        }
        let mut visible = false;
        let mut path =
            PathBuilder::stroke(px(width)).with_style(PathStyle::Stroke(StrokeOptions {
                line_width: width,
                line_cap: LineCap::Round,
                line_join: LineJoin::Round,
                ..Default::default()
            }));
        let at = |t: f32| {
            point(
                px(edge * 0.5 + radius * t.cos()),
                px(edge * 0.5 + radius * t.sin()),
            )
        };
        let radii = point(px(radius), px(radius));
        for i in 0..count {
            let start = angle(2 * i);
            let length = angle(2 * i + 1);
            if !start.is_finite() || !(0.0..=2.0 * PI).contains(&length) {
                return false;
            }
            if length == 0.0 {
                continue;
            }
            visible = true;
            path.move_to(at(start));
            if length > PI {
                path.arc_to(radii, px(0.), false, true, at(start + length * 0.5));
            }
            path.arc_to(radii, px(0.), false, true, at(start + length));
        }
        if !visible {
            return true;
        }
        let Ok(path) = path.build() else { return false };
        let clip = ContentMask {
            bounds: Bounds::new(Default::default(), size(px(edge), px(edge))),
        };
        let (send, receive) = sync_channel(1);
        let job = move |renderer: &mut MetalRenderer| {
            let mut paints = Vec::new();
            PaintedPath::new(path.clone(), 1., clip, rgba(top).into()).append_to(
                &mut paints,
                &mut Vec::new(),
                &mut Vec::new(),
            );
            let bounds = paints[0].bounds;
            let y = bounds.origin.y.as_f32();
            let h = bounds.size.height.as_f32();
            if h <= 0. {
                return;
            }
            let gradient = linear_gradient(
                180.,
                linear_color_stop(rgba(top), -y / h),
                linear_color_stop(rgba(bottom), (edge - y) / h),
            );
            let mut scene = Scene::default();
            scene.insert_primitive(PaintedPath::new(path, 1., clip, gradient));
            scene.finish();
            let dim = DevicePixels(side as i32);
            if let Ok(image) = renderer.render_scene_to_image(&scene, size(dim, dim)) {
                let _ = send.send(image);
            }
        };
        if worker().send(Box::new(job)).is_err() {
            return false;
        }
        let Ok(image) = receive.recv() else {
            return false;
        };
        for (i, &[b, g, r, a]) in image.pixels().iter().enumerate() {
            if a != 0 {
                pixel(i as u32, u32::from_be_bytes([r, g, b, a]));
            }
        }
        true
    })
    .unwrap_or(false)
}

#[cfg(has_effects)]
mod effects {
    include!("effects.rs");
}
#[cfg(has_paths)]
mod paths {
    include!("paths.rs");
}
mod v2;
