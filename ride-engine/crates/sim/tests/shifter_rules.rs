//! Hardware shifters: the standard bindings, a press acting once, and the Zwift Click and Play's bytes, ported from
//! ZephyrKit's `ShifterTests` before the Swift was deleted.

use sim::trainer::shifters::{ButtonPresses, ControllerButton, ShifterAction, ShifterBindings};
use sim::trainer::zwift::{self, Kind, Message, Side};
use std::collections::BTreeSet;
use ControllerButton::*;

fn held(buttons: &[ControllerButton]) -> BTreeSet<ControllerButton> {
    buttons.iter().copied().collect()
}

fn pressed(buttons: &[ControllerButton]) -> Option<Message> {
    Some(Message::Buttons(held(buttons)))
}

#[test]
fn standard_bindings_shift_on_the_shoulders_and_the_dpad() {
    let b = ShifterBindings::standard();
    let action = |button| b.action_for_button(button);
    assert!(action(RightShoulder) == Some(ShifterAction::ShiftUp) && action(LeftShoulder) == Some(ShifterAction::ShiftDown));
    assert!(action(DpadUp) == Some(ShifterAction::ShiftUp) && action(DpadDown) == Some(ShifterAction::ShiftDown));
    assert_eq!(action(B), Some(ShifterAction::ShiftDown));
    assert_eq!(action(A), Some(ShifterAction::Lap));
    assert_eq!(action(Y), Some(ShifterAction::SkipInterval));
    assert_eq!(action(X), Some(ShifterAction::Camera));
    assert_eq!(b.button(ShifterAction::ShiftUp), Some(RightShoulder));
}

#[test]
fn a_held_button_acts_once_when_it_goes_down() {
    let mut presses = ButtonPresses::default();
    assert_eq!(presses.update(&held(&[RightShoulder])), vec![RightShoulder]);
    assert!(presses.update(&held(&[RightShoulder])).is_empty(), "still held");
    assert_eq!(presses.update(&held(&[RightShoulder, A])), vec![A]);
    assert!(presses.update(&held(&[])).is_empty());
    assert_eq!(presses.update(&held(&[RightShoulder])), vec![RightShoulder]);
}

#[test]
fn zwift_click_notifications_read_plus_and_minus() {
    // 0x37, field 1 (plus) and field 2 (minus), 0 while pressed.
    assert_eq!(zwift::parse(&[0x37, 0x08, 0x00, 0x10, 0x01]), pressed(&[RightShoulder]));
    assert_eq!(zwift::parse(&[0x37, 0x08, 0x01, 0x10, 0x00]), pressed(&[LeftShoulder]));
    assert_eq!(zwift::parse(&[0x37, 0x08, 0x01, 0x10, 0x01]), pressed(&[]));
    assert_eq!(zwift::parse(&[0x15]), Some(Message::Idle));
    assert_eq!(zwift::parse(&[0x19, 0x10, 0x5D]), Some(Message::Other(0x19)), "battery");
    assert_eq!(zwift::parse(&[]), None);
}

#[test]
fn zwift_play_notifications_read_each_sides_buttons() {
    // 0x07: field 1 the side (0 right, 1 left), 2–5 the four buttons, 6 on/off, 7 the shifter paddle, 8–9 the joystick.
    let right_shifter =
        [0x07, 0x08, 0x00, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x01, 0x30, 0x01, 0x38, 0x00, 0x40, 0x00, 0x48, 0x00];
    assert_eq!(zwift::parse(&right_shifter), pressed(&[RightShoulder]), "the joystick at rest isn't a press");
    let right_b = [0x07, 0x08, 0x00, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x00, 0x30, 0x01, 0x38, 0x01];
    assert_eq!(zwift::parse(&right_b), pressed(&[B]));
    let left_shifter_and_down = [0x07, 0x08, 0x01, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x00, 0x30, 0x01, 0x38, 0x00];
    assert_eq!(zwift::parse(&left_shifter_and_down), pressed(&[LeftShoulder, DpadDown]));
    // A joystick past 70% spills into a second varint byte without upsetting the fields after it.
    assert_eq!(zwift::varints(&[0x40, 0xC8, 0x01, 0x48, 0x05]), [(8, 200), (9, 5)].into_iter().collect());
}

#[test]
fn zwift_controllers_are_known_by_their_manufacturer_data() {
    assert_eq!(zwift::kind(&[0x4A, 0x09, 0x09, 0x12, 0x34]), Some(Kind::Click));
    assert_eq!(zwift::kind(&[0x4A, 0x09, 0x02, 0x12, 0x34]), Some(Kind::PlayRight));
    assert_eq!(zwift::kind(&[0x4A, 0x09, 0x03]), Some(Kind::PlayLeft));
    assert_eq!(zwift::kind(&[0x4C, 0x00, 0x09]), None);
    assert_eq!(zwift::HANDSHAKE, [0x52, 0x69, 0x64, 0x65, 0x4F, 0x6E]);
    assert!(zwift::is_handshake_reply(&[0x52, 0x69, 0x64, 0x65, 0x4F, 0x6E, 0x01, 0x03]));
}

#[test]
fn a_play_buzzes_with_a_short_wave() {
    // 12 12 0C 0A 0A | 08 side 10 00 | 22 count wave…, as the open implementations send it.
    assert_eq!(
        zwift::vibrate(&zwift::SHIFT_WAVE, Side::Both),
        vec![0x12, 0x12, 0x0C, 0x0A, 0x0A, 0x08, 0x02, 0x10, 0x00, 0x22, 0x04, 0x00, 0x64, 0x64, 0x00]
    );
    assert_eq!(zwift::vibrate(&[10], Side::Right), vec![0x12, 0x12, 0x09, 0x0A, 0x07, 0x08, 0x01, 0x10, 0x00, 0x22, 0x01, 0x0A]);
    assert_eq!(zwift::vibrate(&[0; 20], Side::Both).len(), 5 + 6 + 15, "at most 15 strengths");
}
