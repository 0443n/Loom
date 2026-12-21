use super::*;

impl Painter<'_, '_> {
    pub(super) fn group(&mut self, scene: &mut Scene, mut state: State, i: usize) -> Result<()> {
        let item = &self.items[i];
        let p = item.p;
        match item.op {
            7 => {
                let (bounds, radii) = state.shape(p);
                state = state.with_content_mask(bounds);
                if radii != Radii::default() {
                    state.rounded = Some((bounds, radii));
                }
            }
            9 => state.alpha *= scalar(p, 0).clamp(0., 1.),
            11 => {
                let [a, b, c, d, x, y] = floats(p, 0);
                state.matrix = state
                    .matrix
                    .pre_concat(Transform::from_row(a, b, c, d, x, y));
            }
            66 => return self.draw(scene, state, item.split + 1..item.end),
            _ => bail!("unexpected group"),
        }
        self.draw(scene, state, i + 1..item.end)
    }
}
