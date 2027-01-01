use super::*;

fn gate() -> Portal {
    // Into a gate heading east on the plaza; out of a foot gate 5 km north, 300 m up, riding on north-west.
    let out_dir = Vec3::new(-1.0, 0.0, -1.0).normalize();
    Portal { into: (Vec3::new(10.0, 20.0, -30.0), Vec3::X), out: (Vec3::new(400.0, 320.0, -5030.0), out_dir), far_gate: Vec3::new(400.0, 320.0, -5030.0) + out_dir * 10.0, half_width: 9.0, height: 10.0, ready: true }
}

fn projection() -> Mat4 {
    glam::camera::rh::proj::directx::perspective_infinite_reverse(60f32.to_radians(), 16.0 / 9.0, 0.15)
}

#[test]
fn the_near_gate_carried_through_lands_on_the_far_gate_riding_on() {
    let p = gate();
    let t = p.through();
    assert!(t.transform_point3(p.into.0).distance(p.out.0) < 1e-3);
    assert!(t.transform_vector3(p.into.1).distance(p.out.1) < 1e-5);
    // Up stays up, and the opening's width lies across the far road.
    assert!(t.transform_vector3(Vec3::Y).distance(Vec3::Y) < 1e-5);
    let [a, b, ..] = p.corners().map(|c| t.transform_point3(c));
    assert!(((b - a).dot(p.out.1)).abs() < 1e-3, "the opening stands square to the road out");
}

#[test]
fn a_camera_carried_through_sees_the_far_side_where_the_window_is() {
    let p = gate();
    let camera = glam::camera::rh::view::look_at_mat4(Vec3::new(-12.0, 22.0, -28.0), p.into.0 + Vec3::Y * 4.0, Vec3::Y).inverse();
    let carried = p.through() * camera;
    let (near, far) = (projection() * camera.inverse(), projection() * carried.inverse());
    // A point 30 m on past the far gate shows where that point carried back would show past the near gate.
    let beyond = p.out.0 + p.out.1 * 30.0 + Vec3::new(2.0, 1.5, 0.0);
    let back = p.through().inverse().transform_point3(beyond);
    let (a, b) = (far * beyond.extend(1.0), near * back.extend(1.0));
    assert!((a.xy() / a.w).distance(b.xy() / b.w) < 1e-4);
}

#[test]
fn the_oblique_near_plane_cuts_at_the_far_gate_and_keeps_depth_in_order() {
    let p = gate();
    let camera = p.through() * glam::camera::rh::view::look_at_mat4(Vec3::new(-15.0, 22.0, -30.0), p.into.0 + Vec3::Y * 3.0, Vec3::Y).inverse();
    let clip = oblique(projection(), in_view(camera, p.far_plane())) * camera.inverse();
    let depth = |w: Vec3| {
        let c = clip * w.extend(1.0);
        c.z / c.w
    };
    let on = p.out.0 + Vec3::Y * 2.0;
    assert!((depth(on) - 1.0).abs() < 1e-4, "the far gate's plane is the near plane: {}", depth(on));
    assert!(depth(p.out.0 - p.out.1 * 3.0 + Vec3::Y) > 1.0, "its spur behind is cut away");
    let mut last = 1.0;
    for m in [5.0, 50.0, 500.0, 5000.0] {
        let d = depth(p.out.0 + p.out.1 * m + Vec3::Y * 2.0);
        assert!(d < last && d >= 0.0, "depth {d} at {m} m is past {last}");
        last = d;
    }
    // Only depth changes: where a point lands on screen is the plain projection's.
    let plain = projection() * camera.inverse();
    let w = p.out.0 + p.out.1 * 40.0 + Vec3::new(3.0, 5.0, 1.0);
    let (a, b) = (clip * w.extend(1.0), plain * w.extend(1.0));
    assert!((a.xy() / a.w).distance(b.xy() / b.w) < 1e-5);
}

#[test]
fn the_window_is_scissored_to_the_opening_on_screen() {
    let p = gate();
    let size = (1920, 1080);
    let camera = glam::camera::rh::view::look_at_mat4(p.into.0 - Vec3::X * 60.0 + Vec3::Y * 2.0, p.into.0 + Vec3::Y * 4.0, Vec3::Y).inverse();
    let clip = projection() * camera.inverse();
    let [x, y, w, h] = scissor(clip, &p.corners(), size).expect("on screen");
    assert!(w < size.0 / 2 && h < size.1 / 2 && x > 0 && y > 0, "a gate 60 m off covers part of the frame: {x} {y} {w} {h}");
    // Turned away, nothing; stepped through, the whole frame.
    let away = glam::camera::rh::view::look_at_mat4(p.into.0 - Vec3::X * 60.0, p.into.0 - Vec3::X * 100.0, Vec3::Y).inverse();
    assert!(scissor(projection() * away.inverse(), &p.corners(), size).is_none());
    let inside = glam::camera::rh::view::look_at_mat4(p.into.0 + Vec3::Y * 2.0, p.into.0 + Vec3::new(10.0, 2.0, 0.0), Vec3::Y).inverse();
    assert_eq!(scissor(projection() * inside.inverse(), &p.corners(), size), Some([0, 0, size.0, size.1]));
    // Narrowed to the rect, the clip's sides bound it: its centre stays in, a point beside the gate goes.
    let cull = crate::draw::Frustum::new(narrowed(clip, [x, y, w, h], size));
    let at = |v: Vec3| (v - Vec3::splat(0.1)).to_array();
    assert!(cull.sees(at(p.into.0 + Vec3::Y * 4.0), (p.into.0 + Vec3::Y * 4.1).to_array()));
    let beside = p.into.0 + Vec3::Z * 40.0;
    assert!(!cull.sees(at(beside), (beside + Vec3::splat(0.1)).to_array()));
}

#[test]
fn the_window_opens_near_and_eases_in_as_the_far_side_arrives() {
    assert_eq!(reach(WINDOW_FAR + 1.0), 0.0);
    assert_eq!(reach(WINDOW_FULL - 1.0), 1.0);
    assert_eq!(ease(0.0, true, true), 1.0);
    let mut f = 0.0;
    for _ in 0..10 {
        f = ease(f, true, false);
    }
    assert!(f > 0.2 && f < 0.5, "eased, not popped: {f}");
}

#[test]
fn the_window_takes_the_near_sides_light_until_it_fills_the_frame() {
    let p = gate();
    let turned = glam::Mat3::from_rotation_y(p.yaw()) * p.into.1;
    assert!(turned.distance(p.out.1) < 1e-4, "the turn carries the way in onto the way out");
    assert_eq!(lit_as_near(30.0), 1.0);
    assert_eq!(lit_as_near(2.0), 0.0);
}
