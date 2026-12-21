use super::*;

#[derive(Default)]
pub(in crate::v2) struct Cache {
    tiles: HashMap<Vec<u8>, (Rc<Texture>, bool)>,
    pub(super) retained: Vec<Rc<Texture>>,
}

impl Cache {
    pub(in crate::v2) fn begin(&mut self, reset: bool) {
        self.retained.clear();
        if reset {
            self.tiles.clear()
        }
        for (_, used) in self.tiles.values_mut() {
            *used = false;
        }
    }

    pub(super) fn finish(&mut self) {
        self.tiles.retain(|_, (_, used)| *used);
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
    let mut out = Vec::new();
    for v in parameters {
        out.extend(v.to_le_bytes())
    }
    for (i, item) in items.iter().enumerate() {
        out.extend(item.op.to_le_bytes());
        if i == 0 && item.op == 9 {
            continue;
        }
        out.extend((item.p.len() as u32).to_le_bytes());
        out.extend(item.p);
    }
    out
}
