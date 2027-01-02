//! Rivers and canals as the design writes them beyond their line: banks holding water above the land, flow, the
//! structures where their level steps, and the bridges roads cross them on (spec/composites/island-editor.md, Rivers).
//! A river with banks or flow is *sectioned*: its ground is worked out from its cross-section here, its water drawn
//! only inside its waterline; one with neither keeps the old channel (`AeoliaLand::channels`).

use serde_json::Value;

type R<T> = Result<T, String>;

/// Which side of the line (as it runs) a river's banks stand on.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Sides {
    Both,
    Left,
    Right,
}

impl Sides {
    pub const NAMES: [&'static str; 3] = ["both", "left", "right"];
    pub fn named(s: &str) -> Option<Self> {
        match s {
            "both" => Some(Self::Both),
            "left" => Some(Self::Left),
            "right" => Some(Self::Right),
            _ => None,
        }
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
    /// Whether a point on `side` (1 left of the line, -1 right) has a bank.
    pub fn holds(self, side: f64) -> bool {
        match self {
            Self::Both => true,
            Self::Left => side > 0.0,
            Self::Right => side < 0.0,
        }
    }
}

/// Water held above the land: the crest `freeboard` m over the water, `crest` m wide, falling 1:`slope` to the land
/// and 1:`inner` down to the bed.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Banks {
    pub freeboard: f64,
    pub crest: f64,
    pub slope: f64,
    pub inner: f64,
    pub sides: Sides,
}

impl Default for Banks {
    fn default() -> Self {
        Self { freeboard: 1.4, crest: 4.0, slope: 3.0, inner: 2.0, sides: Sides::Both }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StructureKind {
    Lock,
    Sluice,
    Weir,
    Pont,
}

impl StructureKind {
    pub const NAMES: [&'static str; 4] = ["lock", "sluice", "weir", "pont"];
    pub fn named(s: &str) -> Option<Self> {
        Self::NAMES.iter().position(|n| *n == s).map(|i| [Self::Lock, Self::Sluice, Self::Weir, Self::Pont][i])
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
    /// Whether the water's level may step here.
    pub fn holds_level(self) -> bool {
        self != Self::Pont
    }
}

/// A lock, sluice, weir or pont at `at`: a point index of the river's line plus a share toward the next.
#[derive(Clone, Debug, PartialEq)]
pub struct Structure {
    pub at: f64,
    pub kind: StructureKind,
    pub name: String,
    /// A lock's chamber, length and width in metres.
    pub chamber: Option<[f64; 2]>,
}

/// The kinds of bridge a road may cross a river on; open, so later phases add theirs (arch, suspension, high).
/// `ford`: no bridge, the road dips to the water and through it (a gravel track over a brook).
pub const BRIDGE_KINDS: [&str; 5] = ["stone", "fixed", "bascule", "wooden", "ford"];

/// A road's bridge over one river, as the design sets it; a crossing it doesn't name is stone at the usual clearance.
#[derive(Clone, Debug, PartialEq)]
pub struct RoadBridge {
    pub water: String,
    pub kind: String,
    /// Metres from the water to the deck's underside.
    pub clearance: Option<f64>,
}

/// What a river's design says beyond its line.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct RiverExtras {
    pub banks: Option<Banks>,
    pub flow: f64,
    pub structures: Vec<Structure>,
}

fn num(v: &Value, key: &str, at: &str) -> R<Option<f64>> {
    match v.get(key).filter(|x| !x.is_null()) {
        None => Ok(None),
        Some(x) => x.as_f64().map(Some).ok_or_else(|| format!("{at}.{key}: expected a number")),
    }
}

pub fn decode_banks(v: &Value, at: &str) -> R<Banks> {
    if !v.is_object() {
        return Err(format!("{at}: banks is an object"));
    }
    let d = Banks::default();
    let sides = match v.get("sides").and_then(Value::as_str) {
        None => d.sides,
        Some(s) => Sides::named(s).ok_or_else(|| format!("{at}: no bank sides {s}"))?,
    };
    let banks = Banks {
        freeboard: num(v, "freeboard", at)?.unwrap_or(d.freeboard),
        crest: num(v, "crest", at)?.unwrap_or(d.crest),
        slope: num(v, "slope", at)?.unwrap_or(d.slope),
        inner: num(v, "inner", at)?.unwrap_or(d.inner),
        sides,
    };
    if !(banks.freeboard >= 0.0 && banks.crest >= 0.0 && banks.slope > 0.0 && banks.inner > 0.0) {
        return Err(format!("{at}: banks need freeboard and crest of 0 or more and slopes above 0"));
    }
    Ok(banks)
}

pub fn decode_extras(r: &Value, at: &str) -> R<RiverExtras> {
    let banks = r.get("banks").filter(|b| !b.is_null()).map(|b| decode_banks(b, &format!("{at}.banks"))).transpose()?;
    let flow = num(r, "flow", at)?.unwrap_or(0.0);
    let mut structures = vec![];
    if let Some(list) = r.get("structures").filter(|s| !s.is_null()) {
        for (i, s) in list.as_array().ok_or(format!("{at}.structures: expected an array"))?.iter().enumerate() {
            let here = format!("{at}.structures[{i}]");
            let kind = s.get("kind").and_then(Value::as_str).ok_or(format!("{here}: missing kind"))?;
            let chamber = match s.get("chamber").filter(|c| !c.is_null()) {
                None => None,
                Some(c) => match c.as_array().map(|a| a.iter().filter_map(Value::as_f64).collect::<Vec<_>>()) {
                    Some(v) if v.len() == 2 => Some([v[0], v[1]]),
                    _ => return Err(format!("{here}: a chamber is [length, width] in metres")),
                },
            };
            structures.push(Structure {
                at: num(s, "at", &here)?.ok_or(format!("{here}: missing at"))?,
                kind: StructureKind::named(kind).ok_or_else(|| format!("{here}: no structure kind {kind}"))?,
                name: s.get("name").and_then(Value::as_str).unwrap_or_default().to_owned(),
                chamber,
            });
        }
    }
    Ok(RiverExtras { banks, flow, structures })
}

pub fn decode_bridges(v: &Value, at: &str) -> R<Vec<RoadBridge>> {
    let Some(list) = v.get("bridges").filter(|b| !b.is_null()) else { return Ok(vec![]) };
    let list = list.as_array().ok_or(format!("{at}.bridges: expected an array"))?;
    list.iter()
        .enumerate()
        .map(|(i, b)| {
            let here = format!("{at}.bridges[{i}]");
            Ok(RoadBridge {
                water: b.get("water").and_then(Value::as_str).ok_or(format!("{here}: missing water"))?.to_owned(),
                kind: b.get("kind").and_then(Value::as_str).unwrap_or("stone").to_owned(),
                clearance: num(b, "clearance", &here)?,
            })
        })
        .collect()
}

/// A sectioned river's cross-section at one point of its line: level and width here, how deep its bed lies, its banks.
#[derive(Clone, Copy, Debug)]
pub struct Section {
    pub level: f64,
    pub half: f64,
    pub depth: f64,
    pub banks: Option<Banks>,
}

/// The channel's walls rise 1:2 where it has no banks to set them.
pub const WALL_SLOPE: f64 = 2.0;
/// How far above its water an unbanked sectioned river's walls cut into higher ground, metres.
pub const WALL_REACH: f64 = 30.0;
/// How far below its water a banked river's outer slope reaches down to the land, metres.
pub const POLDER_REACH: f64 = 12.0;
/// An unbanked side's natural lip: this high over the water, metres, a metre wide, then down at the wall's slope. It
/// fills the ground's fine dips beside the water up to `LIP_FILLS` m deep and fades out by twice that: deeper is a spill.
pub const LIP: f64 = 0.3;
pub const LIP_FILLS: f64 = 1.0;

/// How deep a river's bed lies below its water, as the old channels dig them.
pub fn bed_depth(canal: bool, width: f64) -> f64 {
    if canal { 1.2 } else { (0.8 + width * 0.06).min(2.5) }
}

impl Section {
    pub fn inner(&self) -> f64 {
        self.banks.map_or(WALL_SLOPE, |b| b.inner)
    }
    pub fn bed(&self) -> f64 {
        self.level - self.depth
    }
    pub fn crest_height(&self) -> Option<f64> {
        self.banks.map(|b| self.level + b.freeboard)
    }
    /// Metres from the middle to the crest's water side and land side.
    pub fn crest_band(&self) -> Option<(f64, f64)> {
        self.banks.map(|b| {
            let start = self.half + b.freeboard * b.inner;
            (start, start + b.crest)
        })
    }
    /// How far from the middle the section shapes the ground, metres.
    pub fn reach(&self) -> f64 {
        match (self.banks, self.crest_band()) {
            (Some(b), Some((_, end))) => end + (b.freeboard + POLDER_REACH) * b.slope,
            _ => self.half + WALL_REACH * WALL_SLOPE,
        }
    }
    /// The channel's walls `d` m from the middle: the bed, rising through the waterline at the section's half width.
    pub fn cut(&self, d: f64) -> f64 {
        self.bed().max(self.level + (d - self.half) / self.inner())
    }
    /// The bank on a side that has one, `d` m out: up the inner slope, across the crest, down the land side.
    pub fn bank(&self, d: f64) -> Option<f64> {
        let (b, crest, (_, end)) = (self.banks?, self.crest_height()?, self.crest_band()?);
        Some(self.cut(d).min(crest).min(crest - (d - end).max(0.0) / b.slope))
    }
    /// The natural lip `d` m out where the ground beside the water dips a little under it; nothing over a real drop.
    pub fn lip(&self, d: f64, ground: f64) -> f64 {
        let fill = crate::swift::smoothstep(self.level - LIP_FILLS * 2.0, self.level - LIP_FILLS, ground);
        if fill <= 0.0 || d < self.half {
            return f64::MIN;
        }
        let rim = self.cut(d).min(self.level + LIP - (d - self.half - 1.0).max(0.0) / WALL_SLOPE);
        ground + (rim - ground) * fill
    }
    /// The ground `d` m out on `side` (1 left, -1 right): the channel cut into it, the bank raised over it.
    pub fn shape(&self, d: f64, side: f64, ground: f64) -> f64 {
        let cut = ground.min(self.cut(d));
        match self.bank(d).filter(|_| self.banks.is_some_and(|b| b.sides.holds(side))) {
            Some(bank) => cut.max(bank),
            None => cut.max(self.lip(d, ground)),
        }
    }
}
