//! Hardware shifters: which button or key does what in a ride, and edge detection for controllers that report what's
//! held (ZephyrKit `Trainer/Shifters.swift`).

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ControllerButton {
    RightShoulder,
    LeftShoulder,
    RightTrigger,
    LeftTrigger,
    A,
    B,
    X,
    Y,
    DpadUp,
    DpadDown,
    DpadLeft,
    DpadRight,
    Menu,
}

impl ControllerButton {
    pub const ALL: [ControllerButton; 13] = [
        Self::RightShoulder,
        Self::LeftShoulder,
        Self::RightTrigger,
        Self::LeftTrigger,
        Self::A,
        Self::B,
        Self::X,
        Self::Y,
        Self::DpadUp,
        Self::DpadDown,
        Self::DpadLeft,
        Self::DpadRight,
        Self::Menu,
    ];
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum MediaKey {
    VolumeUp,
    VolumeDown,
    PlayPause,
    Next,
    Previous,
}

/// A key on a remote that types: a HID keyboard usage, or a media key.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum ShifterKey {
    Key(i64),
    Media(MediaKey),
}

impl ShifterKey {
    pub fn title(&self) -> String {
        match *self {
            Self::Media(k) => match k {
                MediaKey::VolumeUp => "Volume up",
                MediaKey::VolumeDown => "Volume down",
                MediaKey::PlayPause => "Play/pause",
                MediaKey::Next => "Next track",
                MediaKey::Previous => "Previous track",
            }
            .into(),
            Self::Key(usage) => key_title(usage),
        }
    }
}

/// HID keyboard page names (usage page 0x07) for the keys remotes type.
pub fn key_title(usage: i64) -> String {
    match usage {
        0x04..=0x1D => ((usage - 0x04 + 65) as u8 as char).to_string(),
        0x1E..=0x26 => (usage - 0x1D).to_string(),
        0x27 => "0".into(),
        0x28 => "Return".into(),
        0x29 => "Escape".into(),
        0x2B => "Tab".into(),
        0x2C => "Space".into(),
        0x4B => "Page up".into(),
        0x4E => "Page down".into(),
        0x4F => "Right arrow".into(),
        0x50 => "Left arrow".into(),
        0x51 => "Down arrow".into(),
        0x52 => "Up arrow".into(),
        0x80 => "Volume up".into(),
        0x81 => "Volume down".into(),
        _ => format!("Key {usage}"),
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ShifterAction {
    ShiftUp,
    ShiftDown,
    Lap,
    SkipInterval,
    Pause,
    Camera,
}

/// Which button does what: a button does one thing; an action may have several buttons.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShifterBindings {
    pub actions: BTreeMap<ControllerButton, ShifterAction>,
    pub keys: BTreeMap<ShifterKey, ShifterAction>,
}

impl Default for ShifterBindings {
    fn default() -> Self {
        Self::standard()
    }
}

impl ShifterBindings {
    /// Shoulders, triggers and the d-pad shift (right harder), B shifts down, A laps, Y skips, X cameras, Menu pauses.
    pub fn standard() -> Self {
        use ControllerButton::*;
        use ShifterAction::*;
        let actions = [
            (RightShoulder, ShiftUp),
            (LeftShoulder, ShiftDown),
            (RightTrigger, ShiftUp),
            (LeftTrigger, ShiftDown),
            (DpadUp, ShiftUp),
            (DpadDown, ShiftDown),
            (B, ShiftDown),
            (A, Lap),
            (Y, SkipInterval),
            (X, Camera),
            (Menu, Pause),
        ];
        Self { actions: actions.into_iter().collect(), keys: BTreeMap::new() }
    }

    pub fn action_for_button(&self, button: ControllerButton) -> Option<ShifterAction> {
        self.actions.get(&button).copied()
    }

    pub fn action_for_key(&self, key: ShifterKey) -> Option<ShifterAction> {
        self.keys.get(&key).copied()
    }

    /// The action's first button, in the order buttons are listed.
    pub fn button(&self, action: ShifterAction) -> Option<ControllerButton> {
        ControllerButton::ALL.into_iter().find(|b| self.actions.get(b) == Some(&action))
    }

    /// The action's key, the first by title when several do it.
    pub fn key(&self, action: ShifterAction) -> Option<ShifterKey> {
        let mut keys: Vec<ShifterKey> = self.keys.iter().filter(|(_, a)| **a == action).map(|(k, _)| *k).collect();
        keys.sort_by_key(|k| k.title());
        keys.first().copied()
    }

    /// The action on this button alone; none clears it from every button.
    pub fn bind_button(&mut self, action: ShifterAction, button: Option<ControllerButton>) {
        self.actions.retain(|_, a| *a != action);
        if let Some(b) = button {
            self.actions.insert(b, action);
        }
    }

    /// The action on this key alone, leaving the buttons that do it; none clears the action's key.
    pub fn bind_key(&mut self, action: ShifterAction, key: Option<ShifterKey>) {
        self.keys.retain(|_, a| *a != action);
        if let Some(k) = key {
            self.keys.insert(k, action);
        }
    }
}

/// Each button acts once, when it goes down.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ButtonPresses {
    held: BTreeSet<ControllerButton>,
}

impl ButtonPresses {
    /// The buttons that went down since the last report, in listed order.
    pub fn update(&mut self, now: &BTreeSet<ControllerButton>) -> Vec<ControllerButton> {
        let pressed = ControllerButton::ALL.into_iter().filter(|b| now.contains(b) && !self.held.contains(b)).collect();
        self.held = now.clone();
        pressed
    }
}
