//! Short-lived cross-process lock for the campaign root publication step.

use std::fs::{File, OpenOptions, TryLockError};

use godot::classes::IRefCounted;
use godot::global::Error;
use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted)]
struct DrawingFileLease {
    file: Option<File>,
}

#[godot_api]
impl IRefCounted for DrawingFileLease {
    fn init(_base: Base<RefCounted>) -> Self {
        Self { file: None }
    }
}

#[godot_api]
impl DrawingFileLease {
    /// Keep a stable lock inode across writers. Closing this handle, including
    /// on process exit, releases the lock without removing the marker.
    #[func]
    fn try_acquire(&mut self, absolute_path: GString) -> Error {
        if self.file.is_some() {
            return Error::ERR_ALREADY_IN_USE;
        }
        let Ok(file) = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(absolute_path.to_string())
        else {
            return Error::ERR_CANT_OPEN;
        };
        match file.try_lock() {
            Ok(()) => {
                self.file = Some(file);
                Error::OK
            }
            Err(TryLockError::WouldBlock) => Error::ERR_BUSY,
            Err(TryLockError::Error(_)) => Error::ERR_CANT_OPEN,
        }
    }
}
