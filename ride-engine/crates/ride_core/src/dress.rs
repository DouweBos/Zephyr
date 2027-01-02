//! The riders' kits and the light the app hands in: each rider's colours by cover (the app's theme holds the palette),
//! made into the Rider and Look messages the renderer dresses Zephyr World's bodies and bikes from, and the atmosphere.

use serde::Deserialize;

use crate::live::avatar::PIECES;
use crate::Engine;

type Rgb = [f32; 3];

/// The Garage's choices beyond the parts' paint (Look message 8); bots send none and keep the renderer's own variety.
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LookJson {
    pub design: u8,
    pub sponsor: u8,
    pub helmet: Rgb,
    pub lens: Rgb,
    pub hair: Rgb,
    pub fade: Rgb,
    pub rims: u8,
    pub tan_walls: bool,
    pub hair_style: u8,
    /// The frame ridden: 0 Allround, 1 Ascent, 2 Gale, 3 Gravel (the renderer's `frame`, `frame_climb`, `frame_aero`, `frame_gravel`).
    #[serde(default)]
    pub frame_model: u8,
}

/// A rider's kit: their place (you 0, then the bots), build and frame size, and each part's colour.
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Kit {
    pub index: u8,
    pub build: u8,
    pub frame_scale: f32,
    pub jersey: Rgb,
    pub accent: Rgb,
    pub skin: Rgb,
    pub hair: Rgb,
    pub frame: Rgb,
    pub helmet: Rgb,
    pub lens: Rgb,
    pub socks: Rgb,
    pub shoes: Rgb,
    pub bibs: Rgb,
    pub rubber: Rgb,
    /// The gloves' colour; without one the hands wear the bibs' strap colour.
    #[serde(default)]
    pub gloves: Option<Rgb>,
    #[serde(default)]
    pub look: Option<LookJson>,
}

// The app's Finish order, as the renderer reads it.
const PLAIN: u8 = 0;
const JERSEY: u8 = 1;
const LYCRA: u8 = 2;
const SKIN: u8 = 3;
const RUBBER: u8 = 4;
const PAINT: u8 = 5;
const LENS: u8 = 7;

fn surface(color: Rgb, roughness: f32, clearcoat: f32, sheen: bool, finish: u8, cover: Option<u8>) -> zwl::Surface {
    zwl::Surface { color, roughness, metallic: 0.0, clearcoat, sheen, finish, cover, mesh: zwl::Mesh::default() }
}

impl Kit {
    /// The rider's parts by piece: the body piece carries the frame, lens, bottle and every cover; the shoes their own.
    pub fn rider(&self) -> zwl::Rider {
        let strap = surface(self.bibs, 0.6, 0.0, false, LYCRA, None);
        let covers = [
            surface(self.jersey, 0.68, 0.0, true, JERSEY, Some(0)),
            surface(self.accent, 0.62, 0.0, true, JERSEY, Some(1)),
            surface(self.accent, 0.45, 0.0, false, PLAIN, Some(2)),
            surface(self.bibs, 0.48, 0.0, true, LYCRA, Some(3)),
            surface(self.skin, 0.55, 0.0, false, SKIN, Some(4)),
            surface(self.hair, 0.75, 0.0, true, PLAIN, Some(5)),
            match self.gloves {
                Some(c) => surface(c, 0.6, 0.0, true, LYCRA, Some(6)),
                None => zwl::Surface { cover: Some(6), ..strap.clone() },
            },
            surface(self.socks, 0.85, 0.0, true, JERSEY, Some(7)),
            surface(self.shoes, 0.3, 0.8, false, PAINT, Some(8)),
            surface(self.rubber, 0.7, 0.0, false, RUBBER, Some(9)),
            surface(self.helmet, 0.25, 1.0, false, PAINT, Some(10)),
            surface(self.rubber, 0.7, 0.0, false, RUBBER, Some(11)),
            zwl::Surface { cover: Some(12), ..strap },
        ];
        let mut body = vec![
            surface(self.frame, 0.35, 1.0, false, PAINT, None),
            zwl::Surface { metallic: 1.0, ..surface(self.lens, 0.12, 0.0, false, LENS, None) },
            surface(self.accent, 0.35, 0.0, false, PLAIN, None),
        ];
        body.extend(covers.iter().cloned());
        let mut pieces = vec![Vec::new(); PIECES];
        pieces[0] = body;
        pieces[PIECES - 1] = vec![covers[8].clone(), covers[9].clone()];
        zwl::Rider { index: self.index, build: self.build, frame_scale: self.frame_scale, pieces }
    }

    /// The Look message's payload, when the rider has a Garage look.
    pub fn look_payload(&self) -> Option<Vec<u8>> {
        let look = self.look.as_ref()?;
        let mut out = vec![self.index, look.design, look.sponsor];
        for c in [look.helmet, look.lens, look.hair, look.fade] {
            c.iter().for_each(|v| out.extend(v.to_le_bytes()));
        }
        out.extend([look.rims, look.tan_walls as u8, look.hair_style, look.frame_model]);
        Some(out)
    }
}

/// The hour and the weather, as the app's atmosphere works them out.
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AtmosphereJson {
    pub hour: f32,
    pub sun: Rgb,
    pub moon: Rgb,
    pub key_strength: f32,
    pub key_is_moon: bool,
    pub daylight: f32,
    pub lights: f32,
    pub clouds: f32,
    pub fog: f32,
    pub rain: f32,
    pub wetness: f32,
    pub wind_speed: f32,
    pub wind_from: f32,
}

impl Engine {
    /// Dresses the riders in `kits` (JSON, an array of `Kit`), each look before its rider as the renderer wants it.
    pub fn dress_riders(&mut self, json: &str) -> Result<(), String> {
        let kits: Vec<Kit> = serde_json::from_str(json).map_err(|e| e.to_string())?;
        for kit in kits {
            if let Some(look) = kit.look_payload() {
                self.scene.apply(&self.device, &self.queue, zwl::Message::Other(8, look));
            }
            let k = kit.index as usize;
            if self.frame_scales.len() <= k {
                self.frame_scales.resize(k + 1, 1.0);
            }
            self.frame_scales[k] = kit.frame_scale;
            // Your best's ghost wears your kit and rides your bike.
            if k == 0 {
                self.scene.dress_ghost(&self.device, kit.rider());
            }
            self.scene.apply(&self.device, &self.queue, zwl::Message::Rider(kit.rider()));
        }
        Ok(())
    }

    /// Lights the world for `json` (an `AtmosphereJson`).
    pub fn set_atmosphere(&mut self, json: &str) -> Result<(), String> {
        let a: AtmosphereJson = serde_json::from_str(json).map_err(|e| e.to_string())?;
        let atmosphere = zwl::Atmosphere {
            hour: a.hour,
            sun: a.sun,
            moon: a.moon,
            key_strength: a.key_strength,
            key_is_moon: a.key_is_moon,
            daylight: a.daylight,
            lights: a.lights,
            clouds: a.clouds,
            fog: a.fog,
            rain: a.rain,
            wetness: a.wetness,
            wind_speed: a.wind_speed,
            wind_from: a.wind_from,
        };
        self.scene.apply(&self.device, &self.queue, zwl::Message::Atmosphere(atmosphere));
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_kit_carries_its_paint_and_covers_on_the_body_and_its_shoes_on_their_piece() {
        let json = r#"{"index":2,"build":1,"frameScale":0.97,"jersey":[1,0,0],"accent":[0,1,0],"skin":[0.8,0.6,0.5],
            "hair":[0.1,0.1,0.1],"frame":[0,0,1],"helmet":[1,1,1],"lens":[0,0,0],"socks":[1,1,1],"shoes":[1,1,1],
            "bibs":[0.1,0.1,0.1],"rubber":[0.05,0.05,0.05],
            "look":{"design":3,"sponsor":1,"helmet":[1,1,1],"lens":[0,0,0],"hair":[0,0,0],"fade":[0,0,0],"rims":50,"tanWalls":true,"hairStyle":2}}"#;
        let kit: Kit = serde_json::from_str(json).unwrap();
        let rider = kit.rider();
        assert_eq!(rider.pieces.len(), PIECES);
        assert!(rider.pieces[0].iter().any(|s| s.cover.is_none() && s.finish == PAINT && s.color == [0.0, 0.0, 1.0]));
        assert_eq!(rider.pieces[0].iter().filter(|s| s.cover.is_some()).count(), 13);
        assert_eq!(rider.pieces[PIECES - 1][0].cover, Some(8));
        let look = kit.look_payload().unwrap();
        assert_eq!(look.len(), 3 + 48 + 4);
        assert_eq!((look[0], look[51], look[52], look[53], look[54]), (2, 50, 1, 2, 0), "no frame model rides the Allround");
    }

    #[test]
    fn gloves_dress_the_hands_and_a_look_carries_its_frame_model() {
        let json = r#"{"index":0,"build":0,"frameScale":1,"jersey":[1,0,0],"accent":[0,1,0],"skin":[0.8,0.6,0.5],
            "hair":[0.1,0.1,0.1],"frame":[0,0,1],"helmet":[1,1,1],"lens":[0,0,0],"socks":[1,1,1],"shoes":[1,1,1],
            "bibs":[0.1,0.1,0.1],"rubber":[0.05,0.05,0.05],"gloves":[0.9,0.2,0.1],
            "look":{"design":7,"sponsor":0,"helmet":[1,1,1],"lens":[0,0,0],"hair":[0,0,0],"fade":[0,0,0],"rims":30,"tanWalls":false,"hairStyle":0,"frameModel":2}}"#;
        let kit: Kit = serde_json::from_str(json).unwrap();
        let glove = kit.rider().pieces[0].iter().find(|s| s.cover == Some(6)).cloned().unwrap();
        assert_eq!(glove.color, [0.9, 0.2, 0.1]);
        let look = kit.look_payload().unwrap();
        assert_eq!((look[1], *look.last().unwrap()), (7, 2));
        let bare: Kit = serde_json::from_str(&json.replace(r#""gloves":[0.9,0.2,0.1],"#, "")).unwrap();
        assert_eq!(bare.rider().pieces[0].iter().find(|s| s.cover == Some(6)).unwrap().color, [0.1, 0.1, 0.1], "the strap colour");
    }
}
