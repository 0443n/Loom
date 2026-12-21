use super::stage::{self, corners, rect};
use gpui::{App, Bounds, Corners, ImageFrame, Pixels, RenderImage, Window};
use image::{AnimationDecoder, ImageDecoder, ImageFormat, ImageReader, Limits, RgbaImage, codecs::gif::GifDecoder};
use safer_ffi::prelude::*;
use std::{cell::RefCell, collections::HashMap, fs::File, io::BufReader, path::Path, sync::Arc, time::Duration};

const MAX_SIDE: u32 = 4096;
const MAX_FRAMES: usize = 600;

struct Frame {
    pixels: RgbaImage,
    end: f64,
}

struct Media {
    frames: Vec<Frame>,
    prepared: HashMap<(usize, u32, u8), Arc<RenderImage>>,
}

#[derive(Default)]
struct Store {
    items: HashMap<u32, Media>,
    paths: HashMap<String, u32>,
    retired: Vec<Arc<RenderImage>>,
    next: u32,
}

thread_local! {
    static STORE: RefCell<Store> = RefCell::default();
}

pub struct Draw {
    pub bounds: Bounds<Pixels>,
    image: Bounds<Pixels>,
    radii: Corners<Pixels>,
    data: Arc<RenderImage>,
}

impl Draw {
    pub fn paint(&self, window: &mut Window, _: &mut App) {
        if let Err(e) = window.paint_image(self.bounds, self.image, self.radii, self.data.clone(), 0, false) {
            eprintln!("Loom image: {e}");
        }
    }
}

pub fn sweep(cx: &mut App, window: &mut Window) {
    for image in STORE.with_borrow_mut(|s| std::mem::take(&mut s.retired)) {
        cx.drop_image(image, Some(window));
    }
}

fn decode(path: &Path) -> Option<Vec<Frame>> {
    let mut limits = Limits::default();
    limits.max_image_width = Some(MAX_SIDE);
    limits.max_image_height = Some(MAX_SIDE);
    let mut reader = ImageReader::open(path).ok()?.with_guessed_format().ok()?;
    if reader.format() == Some(ImageFormat::Gif) {
        let mut decoder = GifDecoder::new(BufReader::new(File::open(path).ok()?)).ok()?;
        decoder.set_limits(limits).ok()?;
        let mut end = 0.;
        let frames = decoder.into_frames().take(MAX_FRAMES).map_while(Result::ok).map(|frame| {
            end += Duration::from(frame.delay()).as_secs_f64().max(0.02);
            Frame { pixels: frame.into_buffer(), end }
        });
        return Some(frames.collect::<Vec<_>>()).filter(|f| !f.is_empty());
    }
    reader.limits(limits);
    Some(vec![Frame { pixels: reader.decode().ok()?.into_rgba8(), end: 0. }])
}

fn prepare(pixels: &RgbaImage, tint: u32, opacity: u8) -> Option<Arc<RenderImage>> {
    let [tr, tg, tb, ta] = tint.to_be_bytes();
    let mut data = pixels.clone().into_raw();
    for p in data.chunks_exact_mut(4) {
        let mut alpha = u32::from(p[3]) * u32::from(opacity) / 255;
        if ta > 0 {
            [p[0], p[1], p[2]] = [tr, tg, tb];
            alpha = alpha * u32::from(ta) / 255;
        }
        p.swap(0, 2);
        p[3] = alpha as u8;
    }
    let frame = ImageFrame::from_bgra(pixels.width(), pixels.height(), data, Duration::ZERO).ok()?;
    Some(Arc::new(RenderImage::from_frames([frame])))
}

#[ffi_export]
pub fn loom_image_open(path: char_p::Ref<'_>) -> u32 {
    let path = path.to_str();
    if let Some(id) = STORE.with_borrow(|s| s.paths.get(path).copied()) {
        return id;
    }
    let frames = decode(Path::new(path));
    STORE.with_borrow_mut(|s| {
        let id = match frames {
            Some(frames) => {
                s.next += 1;
                s.items.insert(s.next, Media { frames, prepared: HashMap::new() });
                s.next
            }
            None => 0,
        };
        s.paths.insert(path.to_owned(), id);
        id
    })
}

#[ffi_export]
pub fn loom_image_width(id: u32) -> u32 {
    STORE.with_borrow(|s| s.items.get(&id).map_or(0, |m| m.frames[0].pixels.width()))
}

#[ffi_export]
pub fn loom_image_height(id: u32) -> u32 {
    STORE.with_borrow(|s| s.items.get(&id).map_or(0, |m| m.frames[0].pixels.height()))
}

#[ffi_export]
pub fn loom_image_duration(id: u32) -> f64 {
    STORE.with_borrow(|s| s.items.get(&id).and_then(|m| m.frames.last()).map_or(0., |f| f.end))
}

#[ffi_export]
pub fn loom_image_paint(
    id: u32,
    time: f64,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    ix: f32,
    iy: f32,
    iw: f32,
    ih: f32,
    a: f32,
    b: f32,
    c: f32,
    d: f32,
    tint: u32,
    opacity: f32,
) {
    let data = STORE.with_borrow_mut(|s| {
        let media = s.items.get_mut(&id)?;
        let duration = media.frames.last()?.end;
        let time = if duration > 0. && time.is_finite() { time.max(0.) % duration } else { 0. };
        let index = media.frames.partition_point(|f| f.end <= time).min(media.frames.len() - 1);
        let key = (index, tint, (opacity.clamp(0., 1.) * 255.).round() as u8);
        if let Some(image) = media.prepared.get(&key) {
            return Some(image.clone());
        }
        let image = prepare(&media.frames[index].pixels, tint, key.2)?;
        if media.prepared.len() >= 64 {
            s.retired.extend(media.prepared.drain().map(|(_, image)| image));
        }
        media.prepared.insert(key, image.clone());
        Some(image)
    });
    if let Some(data) = data {
        stage::image(Draw { bounds: rect(x, y, w, h), image: rect(ix, iy, iw, ih), radii: corners(a, b, c, d), data });
    }
}
