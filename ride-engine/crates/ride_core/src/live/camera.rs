//! Where each of the ride's cameras stands and looks (app `Ride/World/RideCameraRig.swift`): the chase, high and side
//! views eased round the rider, the rider's eye bobbing with the stroke, roadside cameras the rider passes, and a drone
//! circling steeply over the trees, close enough for the bunch to fill the frame. None goes under the ground or loses the rider
//! behind a hillside.

use glam::Vec3;
use sim::route::Route;

/// RideCamera's cases in its `allCases` order, which WorldLink's frame `view` carries.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
#[repr(u8)]
pub enum CameraMode {
    #[default]
    Chase = 0,
    FirstPerson,
    Roadside,
    Drone,
    High,
    Side,
}

impl CameraMode {
    pub const ALL: [CameraMode; 6] = [Self::Chase, Self::FirstPerson, Self::Roadside, Self::Drone, Self::High, Self::Side];

    pub fn from_u8(v: u8) -> Self {
        Self::ALL.get(v as usize).copied().unwrap_or_default()
    }
}

/// What the rider is doing this frame, for the cameras to follow.
pub struct Subject<'a> {
    pub route: &'a Route,
    pub distance: f64,
    /// Where the bike meets the road, and the road's heading there.
    pub position: Vec3,
    pub forward: Vec3,
    pub right: Vec3,
    pub lane: f32,
    pub crank: f32,
    pub cadence: f64,
    pub standing: f32,
    pub sprint: f32,
    /// Radians, positive leaning left.
    pub lean: f32,
    pub frame_scale: f32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Shot {
    pub from: Vec3,
    pub look: Vec3,
    pub up: Vec3,
    pub field_of_view: f32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Spot {
    pub distance: f64,
    pub side: f32,
    pub at: Vec3,
}

/// The ground's height at a world (x, z); `f32::NEG_INFINITY` where it isn't known, which never blocks a camera.
pub type Ground<'a> = &'a dyn Fn(f32, f32) -> f32;

#[derive(Debug, Clone, Default)]
pub struct CameraRig {
    pub mode: CameraMode,
    pub(super) spot: Option<Spot>,
    offset: Option<Vec3>,
    orbit: f32,
    pub(super) drone_lift: Option<f32>,
    gaze: Option<Vec3>,
    climb: Option<f32>,
    pub(super) zoom: Option<f32>,
    /// Brought down to the chase camera by a tunnel, whatever camera was chosen.
    tunnelled: bool,
}

pub const UP: Vec3 = Vec3::Y;
/// The rider's eye on the 56 cm frame, over and just behind the head, so the bars and hands sit low in the picture.
const EYE: Vec3 = Vec3::new(0.0, 1.68, -0.02);
const EYE_PITCH: f32 = 25.0 * std::f32::consts::PI / 180.0;
const EYE_FIELD_OF_VIEW: f32 = 80.0;
/// Behind and over the rider, tipped down so the road fills the frame and the rider sits whole in its bottom half.
const CHASE_BACK: f32 = 4.4;
const CHASE_HEIGHT: f32 = 2.1;
const CHASE_SIDE: f32 = 0.2;
const CHASE_PITCH: f32 = 11.0 * std::f32::consts::PI / 180.0;
const CHASE_FIELD_OF_VIEW: f32 = 46.0;
/// The drone's height over the rider and its lens.
pub const DRONE_HEIGHT: f32 = 34.0;
pub const DRONE_FIELD_OF_VIEW: f32 = 34.0;
/// Outside cameras come down to the chase this far before a tunnel's portal, and go back out this far past its end.
pub const TUNNEL_APPROACH_M: f64 = 20.0;
/// Out past a tunnel's end, far enough that the chase trailing the rider is clear of the portal's face before it
/// climbs over the ground again.
const TUNNEL_EXIT_M: f64 = world::tunnel::PORTAL_SETBACK_M + CHASE_BACK as f64 + 3.0;
/// Under a tunnel's roof the chase camera keeps this far below the crown and this far inside the walls' narrowest.
const UNDER_CROWN_M: f32 = 1.0;
const INSIDE_WALLS_M: f32 = 3.0;

/// It aims this far down the road, so it turns into a bend before the rider does.
const CHASE_LOOK_AHEAD_M: f64 = 16.0;

pub(super) fn ease(t: f32, rate: f32) -> f32 {
    1.0 - (-t * rate).exp()
}

pub(super) fn world(p: sim::route::RoutePosition, lift: f32) -> Vec3 {
    Vec3::new(p.x as f32, p.elevation_m as f32 + lift, -p.y as f32)
}

pub(super) fn right_of(heading: f64) -> Vec3 {
    Vec3::new(heading.sin() as f32, 0.0, heading.cos() as f32)
}

impl CameraRig {
    pub fn new() -> Self {
        Self { orbit: 0.6, ..Default::default() }
    }

    pub fn set_mode(&mut self, mode: CameraMode) {
        if mode != self.mode {
            self.mode = mode;
            self.cut();
        }
    }

    /// Carries the eased cameras through a gate that turns the road by `turn` (radians about the vertical): they go
    /// on from where they were relative to the rider, as the camera carried up to the veil already did, while a
    /// roadside camera picks a new spot on the far side.
    pub fn turn(&mut self, turn: f32) {
        let r = glam::Mat3::from_rotation_y(turn);
        self.offset = self.offset.map(|o| r * o);
        self.gaze = self.gaze.map(|g| r * g);
        self.spot = None;
    }

    /// Starts the eased cameras over, so a new camera cuts straight to its place rather than drifting there.
    pub fn cut(&mut self) {
        (self.offset, self.spot, self.drone_lift, self.gaze, self.climb, self.zoom) = (None, None, None, None, None, None);
    }

    pub fn shot(&mut self, s: &Subject, dt: f32, field_of_view: f32, ground: Ground) -> Shot {
        let tunnel = s.route.tunnels.iter().any(|t| s.distance >= t.start_m - TUNNEL_APPROACH_M && s.distance <= t.end_m + TUNNEL_EXIT_M);
        let outside = matches!(self.mode, CameraMode::Drone | CameraMode::High | CameraMode::Side | CameraMode::Roadside);
        if (tunnel && outside != self.tunnelled) || (!tunnel && self.tunnelled) {
            // A cut rather than an ease through the hill.
            self.tunnelled = tunnel && outside;
            self.cut();
        }
        if tunnel {
            return self.in_tunnel(s, dt);
        }
        match self.mode {
            CameraMode::Chase => self.chase(s, dt, ground),
            CameraMode::High | CameraMode::Side => self.eased(s, dt, field_of_view, ground),
            CameraMode::FirstPerson => self.first_person(s, dt),
            CameraMode::Roadside => self.roadside(s, dt, ground),
            CameraMode::Drone => self.drone(s, dt, ground),
        }
    }

    /// The chase or the rider's eye through a tunnel: the hill over it is no ground to climb above, and the chase keeps
    /// under the roof and between the walls.
    fn in_tunnel(&mut self, s: &Subject, dt: f32) -> Shot {
        let open: Ground = &|_, _| f32::NEG_INFINITY;
        if self.mode == CameraMode::FirstPerson {
            return self.first_person(s, dt);
        }
        let mut shot = self.chase(s, dt, open);
        let was = shot.from;
        let behind = s.route.position(s.distance - CHASE_BACK as f64);
        let road = world(behind, 0.0);
        let across = (shot.from - road).dot(right_of(behind.heading));
        shot.from -= right_of(behind.heading) * (across - across.clamp(-INSIDE_WALLS_M, INSIDE_WALLS_M));
        let roof = road.y.max(s.position.y) + world::tunnel::CROWN_M as f32 - UNDER_CROWN_M;
        shot.from.y = shot.from.y.min(roof);
        shot.look += shot.from - was;
        shot
    }

    fn chase(&mut self, s: &Subject, dt: f32, ground: Ground) -> Shot {
        // The grade round the rider, eased, so the frame rides up a climb and over a crest with the road.
        let (behind, ahead) = (s.route.position_toward(s.distance, s.distance - 4.0), s.route.position_toward(s.distance, s.distance + 12.0));
        let rise = (ahead.elevation_m - behind.elevation_m) as f32;
        let wanted = rise.atan2(16.0).clamp(-0.22, 0.22);
        let climb = self.climb.map_or(wanted, |c| c + (wanted - c) * ease(dt, 2.0));
        self.climb = Some(climb);
        let along = s.forward * climb.cos() + UP * climb.sin();
        let goal = -along * CHASE_BACK + UP * CHASE_HEIGHT - s.right * CHASE_SIDE;
        // Eased relative to the rider, so it swings through bends without trailing further back the faster they ride.
        let offset = self.offset.map_or(goal, |o| o + (goal - o) * ease(dt, 4.0));
        self.offset = Some(offset);
        let mut from = s.position + offset;
        from.y = from.y.max(ground(from.x, from.z) + 0.7);
        from = lifted(from, s.position + UP, ground);
        // Half way to the road ahead in a bend, then down the grade and tipped down to it.
        let road = s.route.position_toward(s.distance, s.distance + CHASE_LOOK_AHEAD_M);
        let toward = Vec3::new(road.x as f32, 0.0, -road.y as f32) + right_of(road.heading) * s.lane - Vec3::new(s.position.x, 0.0, s.position.z);
        let flat = (s.forward + if toward.length() > 1.0 { toward.normalize() } else { s.forward }).normalize();
        let pitch = climb - CHASE_PITCH;
        let look = flat * pitch.cos() + UP * pitch.sin();
        let look = self.gaze.map_or(look, |g| g + (look - g) * ease(dt, 4.0)).normalize();
        self.gaze = Some(look);
        Shot { from, look: from + look * 10.0, up: UP, field_of_view: CHASE_FIELD_OF_VIEW }
    }

    fn eased(&mut self, s: &Subject, dt: f32, field_of_view: f32, ground: Ground) -> Shot {
        let (goal, look) = if self.mode == CameraMode::High {
            (s.position - s.forward * 16.0 + UP * 10.0, s.position + s.forward * 12.0)
        } else {
            (s.position + s.right * 3.6 + UP * 1.2 + s.forward * 0.8, s.position + UP * 0.85)
        };
        let wanted = goal - s.position;
        let offset = self.offset.map_or(wanted, |o| o + (wanted - o) * ease(dt, 4.0));
        self.offset = Some(offset);
        let mut from = s.position + offset;
        from.y = from.y.max(ground(from.x, from.z) + 0.7);
        from = lifted(from, s.position + UP, ground);
        Shot { from, look, up: UP, field_of_view }
    }

    fn first_person(&mut self, s: &Subject, dt: f32) -> Shot {
        // The head comes forward and up out of the saddle, lower and further forward sprinting.
        let (standing, sprint) = (s.standing * (1.0 - s.sprint), s.standing * s.sprint);
        let mut local = EYE * Vec3::new(1.0, s.frame_scale, s.frame_scale);
        local += Vec3::new(0.0, 0.05, -0.16) * standing + Vec3::new(0.0, -0.07, -0.1) * sprint;
        // Bobbing with each stroke: barely seated, more and swaying side to side out of the saddle.
        let pedalling = (s.cadence / 40.0).min(1.0) as f32;
        local.y += (s.crank * 2.0).sin() * (0.004 + 0.018 * s.standing) * pedalling;
        local.x += s.crank.sin() * 0.035 * s.standing * pedalling;
        let lean_up = UP * s.lean.cos() - s.right * s.lean.sin();
        let eye = s.position + s.right * local.x + lean_up * local.y - s.forward * local.z;
        let ahead = s.route.position_toward(s.distance, s.distance + 14.0);
        let along = (world(ahead, 1.5) + s.right * s.lane - eye).normalize();
        let flat = Vec3::new(along.x, 0.0, along.z).normalize();
        let pitch = along.y.clamp(-0.5, 0.5).asin() - EYE_PITCH;
        let look = flat * pitch.cos() + UP * pitch.sin();
        let look = self.gaze.map_or(look, |g| g + (look - g) * ease(dt, 6.0)).normalize();
        self.gaze = Some(look);
        let roll = s.crank.sin() * 0.012 * s.standing * pedalling;
        let up = (lean_up + s.right * roll).normalize();
        Shot { from: eye, look: eye + look * 10.0, up, field_of_view: EYE_FIELD_OF_VIEW }
    }

    fn drone(&mut self, s: &Subject, dt: f32, ground: Ground) -> Shot {
        // Steep and well over the tallest trees (a poplar grows to about 21 m), on a long lens so the bunch still fills
        // the frame; the renderer dissolves any crown left in the line to the rider (`drone_sight`).
        const RADIUS: f32 = 12.0;
        const LAP_S: f32 = 120.0;
        const HEIGHT: f32 = DRONE_HEIGHT;
        const CLEARANCE: f32 = 30.0;
        self.orbit += dt * 2.0 * std::f32::consts::PI / LAP_S;
        let rider = s.position + UP;
        let around = Vec3::new(self.orbit.cos(), 0.0, self.orbit.sin()) * RADIUS;
        let mut from = s.position + around;
        // High over the ground under it and clear of the hillside between it and the rider.
        let mut lift = HEIGHT.max(ground(from.x, from.z) - s.position.y + CLEARANCE);
        while lift < 90.0 && !clear(s.position + around + UP * lift, rider, ground) {
            lift += 6.0;
        }
        let eased = self.drone_lift.map_or(lift, |l| l + (lift - l) * ease(dt, 1.5));
        self.drone_lift = Some(eased);
        from.y = s.position.y + eased.max(ground(from.x, from.z) - s.position.y + CLEARANCE * 0.6);
        Shot { from, look: rider, up: UP, field_of_view: DRONE_FIELD_OF_VIEW }
    }
}

/// The ground stays below the line from `a` to `b`.
pub fn clear(a: Vec3, b: Vec3, ground: Ground) -> bool {
    (1..12).all(|k| {
        let p = a + (b - a) * (k as f32 / 12.0);
        ground(p.x, p.z) < p.y - 0.5
    })
}

/// Raised until the hillside no longer stands between the camera and the rider.
pub fn lifted(mut from: Vec3, target: Vec3, ground: Ground) -> Vec3 {
    for _ in 0..8 {
        if clear(from, target, ground) {
            break;
        }
        from.y += 1.0;
    }
    from
}
