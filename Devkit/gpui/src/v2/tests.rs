use super::*;

const RED: u32 = 0xff0000ff;
const GREEN: u32 = 0x00ff00ff;
const BLUE: u32 = 0x0000ffff;
const WHITE: u32 = 0xffffffff;
const F: fn(f32) -> u32 = f32::to_bits;

struct List(Vec<u8>);

impl List {
    fn new() -> Self {
        let mut list = Self(Vec::new());
        list.push(1, &[2, 0, 1, 0, 0, 0]);
        list
    }

    fn push(&mut self, op: u32, p: &[u32]) {
        for w in [op, 8 + p.len() as u32 * 4].iter().chain(p) {
            self.0.extend(w.to_le_bytes());
        }
    }

    fn quad(&mut self, [x, y, w, h]: [f32; 4], color: u32) {
        self.push(
            3,
            &[
                F(x),
                F(y),
                F(w),
                F(h),
                0,
                0,
                0,
                0,
                color,
                0,
                0,
                0,
                0,
                0,
                0,
                0,
            ],
        )
    }

    fn upload(&mut self, generation: u32) {
        self.push(
            13,
            &[
                1, 0, generation, 0, 2, 1, 12, 0xff0000ff, 0x80008000, 0xdeadbeef,
            ],
        );
    }

    fn image(&mut self, generation: u32, x: f32, y: f32) {
        self.push(
            5,
            &[
                1,
                0,
                generation,
                0,
                F(x),
                F(y),
                F(16.),
                F(16.),
                0,
                0,
                0,
                0,
                F(0.5),
                0,
                F(0.5),
                F(1.),
                F(1.),
            ],
        );
    }

    fn finish(mut self) -> Vec<u8> {
        self.push(2, &[]);
        self.0
    }
}

fn surface(w: u32, h: u32) -> Surface {
    Surface::new(
        MetalRenderer::new_headless(Default::default()).unwrap(),
        w,
        h,
        1.,
    )
    .unwrap()
}

fn check(pixels: &[u8], width: usize, x: usize, y: usize, rgba: [u8; 4]) {
    let i = (y * width + x) * 4;
    let actual = [pixels[i + 2], pixels[i + 1], pixels[i], pixels[i + 3]];
    assert!(
        actual.iter().zip(rgba).all(|(a, b)| a.abs_diff(b) <= 4),
        "at ({x},{y}) expected {rgba:?}, got {actual:?}"
    );
}

#[test]
fn fixed_list_to_png() {
    let mut list = List::new();
    list.push(
        3,
        &[
            F(8.),
            F(8.),
            F(64.),
            F(48.),
            F(12.),
            F(4.),
            F(8.),
            0,
            RED,
            F(3.),
            WHITE,
            F(4.),
            F(5.),
            F(2.),
            F(2.),
            0x000000cc,
        ],
    );
    list.push(
        4,
        &[
            F(88.),
            F(8.),
            F(100.),
            F(48.),
            0,
            0,
            0,
            0,
            0,
            0,
            F(1.),
            0,
            3,
            0,
            RED,
            F(0.5),
            GREEN,
            F(1.),
            BLUE,
        ],
    );
    list.push(
        7,
        &[
            F(8.),
            F(72.),
            F(48.),
            F(48.),
            F(20.),
            F(20.),
            F(20.),
            F(20.),
        ],
    );
    list.quad([0., 64., 64., 64.], BLUE);
    list.quad([24., 90., 16., 12.], WHITE);
    list.push(8, &[]);
    list.push(9, &[F(0.5)]);
    list.quad([72., 72., 32., 48.], RED);
    list.quad([88., 72., 32., 48.], BLUE);
    list.push(10, &[]);
    list.upload(1);
    list.image(1, 136., 72.);
    list.push(11, &[0, F(1.), F(-1.), 0, F(184.), F(80.)]);
    list.quad([0., 0., 32., 16.], GREEN);
    list.push(12, &[]);
    let frame = list.finish();
    let file = std::path::Path::new("target/gpui-v2.png");
    assert!(render_png(200, 128, 1., &frame, file));
    let pixels = headless(200, 128, 1., &frame).unwrap();
    let at = |x, y, rgba| check(&pixels, 200, x, y, rgba);
    at(8, 8, [0; 4]);
    at(32, 9, [255; 4]);
    at(32, 22, [255, 0, 0, 255]);
    assert!(pixels[(59 * 200 + 40) * 4 + 3] > 64);
    at(88, 28, [252, 3, 0, 255]);
    at(138, 28, [0, 252, 3, 255]);
    at(187, 28, [0, 3, 252, 255]);
    at(9, 73, [0; 4]);
    at(32, 96, [255; 4]);
    at(32, 82, [0, 0, 255, 255]);
    at(80, 90, [255, 0, 0, 128]);
    at(92, 90, [0, 0, 255, 128]);
    at(144, 80, [0, 255, 0, 128]);
    at(172, 108, [0, 255, 0, 255]);
    at(186, 108, [0; 4]);
}

#[test]
fn mask_transform_and_diagonal_gradient() {
    let mut list = List::new();
    list.push(11, &[F(1.), 0, 0, F(1.), F(4.), F(2.)]);
    list.push(66, &[]);
    list.quad([0., 0., 16., 16.], 0xffffff80);
    list.push(67, &[]);
    list.quad([8., 0., 16., 16.], RED);
    list.push(68, &[]);
    list.push(12, &[]);
    list.push(
        4,
        &[
            0,
            F(20.),
            F(80.),
            F(40.),
            0,
            0,
            0,
            0,
            0,
            0,
            F(1.),
            F(1.),
            2,
            0,
            RED,
            F(1.),
            BLUE,
        ],
    );
    list.push(
        4,
        &[
            0,
            F(60.),
            F(80.),
            F(40.),
            0,
            0,
            0,
            0,
            0,
            0,
            F(1.),
            F(1.),
            3,
            0,
            RED,
            F(0.5),
            GREEN,
            F(1.),
            BLUE,
        ],
    );
    list.push(11, &[F(1.), 0, F(0.5), F(1.), F(96.), F(8.)]);
    list.quad([0., 0., 8., 32.], WHITE);
    list.push(12, &[]);
    let pixels = headless(128, 100, 1., &list.finish()).unwrap();
    let at = |x, y, rgba| check(&pixels, 128, x, y, rgba);
    at(10, 3, [0; 4]);
    at(13, 3, [255, 0, 0, 128]);
    at(21, 3, [0; 4]);
    at(20, 49, [128, 0, 128, 255]);
    at(20, 89, [0, 255, 0, 255]);
    at(20, 69, [128, 127, 0, 255]);
    at(100, 36, [0; 4]);
    at(114, 36, [255; 4]);
}

#[test]
fn resource_lifetime_and_atomic_validation() {
    let mut s = surface(32, 32);
    let mut first = List::new();
    first.upload(1);
    first.image(1, 0., 0.);
    s.prepare(&first.finish()).unwrap();
    let old = Rc::downgrade(&s.resources.images[&1].1);
    let mut failed = List::new();
    failed.upload(2);
    failed.push(8, &[]);
    assert!(s.prepare(&failed.finish()).is_err());
    assert_eq!(s.resources.images[&1].0, 1);
    let mut second = List::new();
    second.upload(2);
    second.push(14, &[1, 0, 1, 0]);
    second.image(2, 0., 0.);
    s.prepare(&second.finish()).unwrap();
    assert!(old.upgrade().is_none());
    let mut stale = List::new();
    stale.image(1, 0., 0.);
    assert!(s.prepare(&stale.finish()).is_err());
    let mut release = List::new();
    release.push(14, &[1, 0, 2, 0]);
    let current = Rc::downgrade(&s.resources.images[&1].1);
    s.prepare(&release.finish()).unwrap();
    assert!(s.resources.images.is_empty() && current.upgrade().is_none());
    let mut invalid = List::new();
    invalid.push(9, &[F(f32::NAN)]);
    invalid.push(10, &[]);
    assert!(s.prepare(&invalid.finish()).is_err());
    let mut malformed = List::new().finish();
    malformed[8] = 3;
    assert!(s.prepare(&malformed).is_err());
    for len in 0..malformed.len() {
        assert!(s.prepare(&malformed[..len]).is_err());
    }
}
