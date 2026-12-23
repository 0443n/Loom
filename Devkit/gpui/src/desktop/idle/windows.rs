use safer_ffi::prelude::*;
use winsafe::{GetLastInputInfo, GetTickCount64};

#[ffi_export]
pub fn loom_idle_last_input() -> i64 {
    GetLastInputInfo().map_or(-1, |info| info.dwTime.into())
}

#[ffi_export]
pub fn loom_idle_ticks() -> u64 {
    GetTickCount64()
}
