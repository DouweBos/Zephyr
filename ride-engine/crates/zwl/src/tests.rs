use super::*;

/// Writes messages as WorldLink.swift's Writer does.
#[derive(Default)]
struct W(Vec<u8>);

impl W {
    fn u8(&mut self, v: u8) -> &mut Self {
        self.0.push(v);
        self
    }
    fn u32(&mut self, v: u32) -> &mut Self {
        self.0.extend(v.to_le_bytes());
        self
    }
    fn i32(&mut self, v: i32) -> &mut Self {
        self.0.extend(v.to_le_bytes());
        self
    }
    fn f32s(&mut self, v: &[f32]) -> &mut Self {
        v.iter().for_each(|f| self.0.extend(f.to_le_bytes()));
        self
    }
    fn triangle(&mut self) -> &mut Self {
        self.u32(3).f32s(&[0., 0., 0., 1., 0., 0., 0., 1., 0.]).f32s(&[0., 0., 1., 0., 0., 1., 0., 0., 1.]).f32s(&[0.; 6]);
        self.u32(3).u32(0).u32(1).u32(2)
    }
    fn message(&self, kind: Kind) -> Vec<u8> {
        let mut out = vec![kind as u8];
        out.extend((self.0.len() as u32).to_le_bytes());
        out.extend(&self.0);
        out
    }
}

fn identity() -> [f32; 12] {
    [1., 0., 0., 0., 1., 0., 0., 0., 1., 5., 6., 7.]
}

#[test]
fn readsATileWithItsMeshesAndInstances() {
    let mut w = W::default();
    w.u8(1).i32(-3).i32(4).triangle().triangle().u32(0).u32(0).u32(1).u8(7).u8(2).f32s(&identity());
    let messages = messages(&w.message(Kind::Tile)).unwrap();
    let Message::Tile(tile) = &messages[0] else { panic!("not a tile") };
    assert_eq!(tile.key, TileKey { level: 1, x: -3, y: 4 });
    assert_eq!(tile.terrain.indices, vec![0, 1, 2]);
    assert_eq!(tile.road.positions[1], [1., 0., 0.]);
    assert!(tile.water.is_empty());
    assert_eq!((tile.instances[0].kind, tile.instances[0].variant), (7, 2));
    assert_eq!(tile.instances[0].transform.origin, [5., 6., 7.]);
}

#[test]
fn olderStreamsLeaveOutWaterAndTheView() {
    let mut hello = W::default();
    hello.u32(6).f32s(&[0.5, 0., 1., 0.]);
    let mut tile = W::default();
    tile.u8(0).i32(0).i32(0).triangle().triangle().u32(0);
    let mut frame = W::default();
    frame.f32s(&identity()).f32s(&[60.]).u8(1).u8(1).f32s(&identity()).f32s(&[0.5, 0.]);
    let bytes = [hello.message(Kind::Hello), tile.message(Kind::Tile), frame.message(Kind::Frame)].concat();
    let messages = messages(&bytes).unwrap();
    assert!(matches!(&messages[1], Message::Tile(t) if t.water.is_empty() && t.instances.is_empty()));
    let Message::Frame(f) = &messages[2] else { panic!("not a frame") };
    assert_eq!((f.field_of_view, f.riders[0].standing, f.view), (60., 0.5, 0));
}

#[test]
fn waitsForAWholeMessage() {
    let mut w = W::default();
    w.u8(0).i32(1).i32(2);
    let bytes = w.message(Kind::TileRemove);
    let mut reader = Reader::new();
    reader.feed(&bytes[..6]);
    assert!(reader.next().is_none());
    reader.feed(&bytes[6..]);
    assert!(matches!(reader.next(), Some(Ok(Message::TileRemove(TileKey { level: 0, x: 1, y: 2 })))));
}

#[test]
fn refusesAnIndexPastTheVertices() {
    let mut w = W::default();
    w.u8(0).i32(0).i32(0).u32(1).f32s(&[0.; 8]).u32(3).u32(0).u32(0).u32(5);
    assert_eq!(messages(&w.message(Kind::Tile)).unwrap_err(), Error::BadIndex { index: 5, vertices: 1 });
}

#[test]
fn keepsWhatItDoesNotDecode() {
    let mut w = W::default();
    w.u8(1).u8(0);
    assert!(matches!(&messages(&w.message(Kind::Tags)).unwrap()[0], Message::Other(9, p) if p == &[1, 0]));
}

/// A real recording from WorldLinkTests, when one is named: `ZWL_RECORDING=<file.zwl.gz> cargo test`.
#[test]
fn readsARecordingToTheEnd() {
    let Ok(path) = std::env::var("ZWL_RECORDING") else { return };
    let bytes = read_recording(Path::new(&path)).unwrap();
    let all = messages(&bytes).unwrap();
    let tiles = all.iter().filter(|m| matches!(m, Message::Tile(_))).count();
    let frames = all.iter().filter(|m| matches!(m, Message::Frame(_))).count();
    assert!(tiles > 0 && frames > 0, "{tiles} tiles, {frames} frames");
}
