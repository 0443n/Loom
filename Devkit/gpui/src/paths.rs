use crate::effects::Packet;
use gpui::{
    ContentMask, FillOptions, FillRule, PaintedPath, PathStyle, ScaledPixels, Scene, point, px,
    rgba,
};
use tiny_skia_path::{
    LineCap, LineJoin, Path, PathBuilder, PathSegment, Point, Stroke, StrokeDash, Transform,
};

fn decode(commands: &[u8]) -> Option<PathBuilder> {
    let mut input = Packet(commands);
    let mut path = PathBuilder::new();
    while !input.0.is_empty() {
        let verb = input.word()?;
        if path.is_empty() && verb != 0 {
            return None;
        }
        let mut coordinate = || input.scalar().filter(|n| n.abs() <= 1e7);
        let (x, y) = (coordinate()?, coordinate()?);
        let (u, v) = (coordinate()?, coordinate()?);
        let (s, t) = (coordinate()?, coordinate()?);
        match verb {
            0 => path.move_to(x, y),
            1 => path.line_to(x, y),
            2 => path.quad_to(x, y, u, v),
            3 => path.cubic_to(x, y, u, v, s, t),
            4 => path.close(),
            _ => return None,
        }
    }
    Some(path)
}

fn lerp(a: Point, b: Point, f: f32) -> Point {
    a + (b - a) * Point::from_xy(f, f)
}

#[derive(Default)]
struct Measure {
    edges: Vec<(Point, Point, f32, bool)>,
    length: f32,
    moved: bool,
}

impl Measure {
    fn line(&mut self, a: Point, b: Point) -> Option<()> {
        if self.edges.len() >= 262144 {
            return None;
        }
        let length = a.distance(b);
        if length > 0. {
            self.edges.push((a, b, length, self.moved));
            self.length += length;
            self.moved = false;
        }
        Some(())
    }

    fn cubic(&mut self, [a, b, c, d]: [Point; 4], tolerance: f32, depth: u8) -> Option<()> {
        if depth == 0
            || (b.distance(lerp(a, d, 1. / 3.)) <= tolerance
                && c.distance(lerp(a, d, 2. / 3.)) <= tolerance)
        {
            return self.line(a, d);
        }
        let (ab, bc, cd) = (lerp(a, b, 0.5), lerp(b, c, 0.5), lerp(c, d, 0.5));
        let (p, q) = (lerp(ab, bc, 0.5), lerp(bc, cd, 0.5));
        let mid = lerp(p, q, 0.5);
        self.cubic([a, ab, p, mid], tolerance, depth - 1)?;
        self.cubic([mid, q, cd, d], tolerance, depth - 1)
    }
}

fn trim(path: &Path, from: f32, to: f32, scale: f32) -> Option<Path> {
    let mut measure = Measure::default();
    let mut pos = Point::default();
    let mut first = pos;
    let tolerance = 0.06 / scale;
    for segment in path.segments() {
        pos = match segment {
            PathSegment::MoveTo(p) => {
                first = p;
                measure.moved = true;
                p
            }
            PathSegment::LineTo(p) => {
                measure.line(pos, p)?;
                p
            }
            PathSegment::QuadTo(c, p) => {
                measure.cubic(
                    [pos, lerp(pos, c, 2. / 3.), lerp(p, c, 2. / 3.), p],
                    tolerance,
                    14,
                )?;
                p
            }
            PathSegment::CubicTo(a, b, p) => {
                measure.cubic([pos, a, b, p], tolerance, 14)?;
                p
            }
            PathSegment::Close => {
                measure.line(pos, first)?;
                first
            }
        }
    }
    let (start, end) = (measure.length * from, measure.length * to);
    let mut offset = 0.;
    let mut out = PathBuilder::new();
    for (a, b, length, moved) in measure.edges {
        if offset >= end {
            break;
        }
        if offset + length > start {
            if moved || out.is_empty() {
                let p = lerp(a, b, ((start - offset) / length).max(0.));
                out.move_to(p.x, p.y);
            }
            let p = lerp(a, b, ((end - offset) / length).min(1.));
            out.line_to(p.x, p.y);
        }
        offset += length;
    }
    out.finish()
}

fn draw(
    scene: &mut Scene,
    commands: &[u8],
    style: &[u8],
    affine: [f32; 6],
    mask: ContentMask<ScaledPixels>,
) -> Option<()> {
    let mut input = Packet(style);
    let paint = input.word()?;
    let color = input.word()?;
    let width = input.scalar()?;
    let line_cap = match input.word()? {
        0 => LineCap::Butt,
        1 => LineCap::Round,
        2 => LineCap::Square,
        _ => return None,
    };
    let line_join = match input.word()? {
        0 => LineJoin::Miter,
        1 => LineJoin::Round,
        2 => LineJoin::Bevel,
        _ => return None,
    };
    let rule = match input.word()? {
        0 => FillRule::NonZero,
        1 => FillRule::EvenOdd,
        _ => return None,
    };
    let miter_limit = input.scalar()?;
    let from = input.scalar()?.clamp(0., 1.);
    let to = input.scalar()?.clamp(0., 1.);
    let phase = input.scalar()?;
    let count = input.word()? as usize;
    if count > 4096
        || input.0.len() != count * 4
        || paint > 1
        || commands.len() > 262144 * 28
        || !affine.iter().all(|x| x.is_finite())
    {
        return None;
    }
    let dash = if count > 0 {
        let mut lengths = (0..count)
            .map(|_| input.scalar())
            .collect::<Option<Vec<_>>>()?;
        if count % 2 == 1 {
            lengths.extend_from_within(..);
        }
        Some(StrokeDash::new(lengths, phase)?)
    } else {
        None
    };
    let [a, b, c, d, tx, ty] = affine;
    let Some(mut path) = decode(commands)?.finish() else {
        return Some(());
    };
    let fill_rule = if paint == 1 {
        if width <= 0. || from >= to {
            return Some(());
        }
        let scale = a.hypot(b).max(c.hypot(d)).clamp(1., 64.);
        if from > 0. || to < 1. {
            let Some(part) = trim(&path, from, to, scale) else {
                return Some(());
            };
            path = part;
        }
        if let Some(dash) = dash {
            let Some(parts) = path.dash(&dash, scale) else {
                return Some(());
            };
            path = parts;
        }
        let stroke = Stroke {
            width,
            line_cap,
            line_join,
            miter_limit,
            dash: None,
        };
        let Some(outline) = path.stroke(&stroke, scale) else {
            return Some(());
        };
        path = outline;
        FillRule::NonZero
    } else {
        rule
    };
    let path = path.transform(Transform::from_row(a, b, c, d, tx, ty))?;
    let mut builder =
        gpui::PathBuilder::fill().with_style(PathStyle::Fill(FillOptions { fill_rule }));
    let at = |p: Point| point(px(p.x), px(p.y));
    for segment in path.segments() {
        match segment {
            PathSegment::MoveTo(p) => builder.move_to(at(p)),
            PathSegment::LineTo(p) => builder.line_to(at(p)),
            PathSegment::QuadTo(c, p) => builder.curve_to(at(p), at(c)),
            PathSegment::CubicTo(a, b, p) => builder.cubic_bezier_to(at(p), at(a), at(b)),
            PathSegment::Close => builder.close(),
        }
    }
    let clip = ContentMask {
        bounds: mask.bounds.map(|v| px(v.0)),
    };
    scene.insert_primitive(PaintedPath::new(
        builder.build().ok()?,
        1.,
        clip,
        rgba(color).into(),
    ));
    Some(())
}

pub(crate) fn paint(
    scene: &mut Scene,
    commands: &[u8],
    style: &[u8],
    affine: [f32; 6],
    mask: ContentMask<ScaledPixels>,
) -> bool {
    draw(scene, commands, style, affine, mask).is_some()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trim_crosses_contours_without_joining_them() {
        let mut path = PathBuilder::new();
        for y in [10., 30.] {
            path.move_to(10., y);
            path.line_to(90., y);
        }
        let part = trim(&path.finish().unwrap(), 0.25, 0.875, 1.).unwrap();
        assert_eq!(
            part.points(),
            &[
                Point::from_xy(50., 10.),
                Point::from_xy(90., 10.),
                Point::from_xy(10., 30.),
                Point::from_xy(70., 30.)
            ]
        );
    }

    #[test]
    fn trim_includes_closing_edge() {
        let path =
            PathBuilder::from_rect(tiny_skia_path::Rect::from_xywh(0., 0., 20., 20.).unwrap());
        let part = trim(&path, 0.75, 1., 2.).unwrap();
        assert_eq!(
            part.points(),
            &[Point::from_xy(0., 20.), Point::from_xy(0., 0.)]
        );
    }

    #[test]
    fn reject_invalid_commands() {
        let mut bytes = [0; 56];
        bytes[28] = 5;
        assert!(decode(&bytes).is_none());
        bytes[28] = 3;
        assert!(decode(&bytes[..55]).is_none());
        bytes[32..36].copy_from_slice(&f32::INFINITY.to_le_bytes());
        assert!(decode(&bytes).is_none());
    }
}
