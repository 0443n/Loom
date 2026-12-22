mod cache;
mod decode;
mod table;
#[cfg(test)]
mod tests;

use gpui::BackdropEffect;
use std::cell::RefCell;

thread_local! {
    static CACHE: RefCell<cache::Cache> = RefCell::default();
}

pub fn decode(bytes: &[u8]) -> Option<BackdropEffect> {
    CACHE.with_borrow_mut(|cache| decode::decode(bytes, cache))
}
