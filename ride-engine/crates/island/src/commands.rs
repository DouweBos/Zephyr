//! The island editor's commands, one table for the CLI and the MCP tools (the name with underscores), each with its
//! arguments as a JSON schema. Edits change the design; queries read it.
use crate::json::Json;
use std::sync::OnceLock;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Kind {
    Edit,
    Query,
    Session,
    Asset,
    /// An edit of the placed models (`instances`), not the design.
    Instance,
}

#[derive(Clone, Debug)]
pub enum Shape {
    String,
    Number,
    Integer,
    Boolean,
    OneOf(Vec<String>),
    Point,
    Path,
    Polygon,
    /// Shares along a road: `[[from, to], …]`, each 0 to 1.
    Spans,
    /// A list of ids: `["a", "b"]`.
    Strings,
    NullableNumber,
    Pick,
    Edits,
    /// A coast ring: `[[x, y, kind], [x, y, "cliff", height], …]`, at least three.
    Coast,
    Sectors,
    /// A list of numbers, or null to clear it.
    NullableNumbers,
    /// A string, or null to clear it.
    NullableString,
    /// A river's banks: `{freeboard, crest, slope, inner, sides}`, or null for none.
    Banks,
}

#[derive(Clone, Debug)]
pub struct Param {
    pub name: String,
    pub shape: Shape,
    pub summary: String,
    pub required: bool,
}

#[derive(Clone, Debug)]
pub struct Command {
    pub name: String,
    pub kind: Kind,
    pub summary: String,
    pub params: Vec<Param>,
}

impl Command {
    /// The MCP tool name: snake case.
    pub fn tool_name(&self) -> String {
        self.name.replace('-', "_")
    }

    /// The arguments as a JSON schema object.
    pub fn schema(&self) -> Json {
        let properties = self
            .params
            .iter()
            .map(|p| {
                let mut s = schema(&p.shape);
                s.put("description", Json::str(&p.summary));
                (p.name.clone(), s)
            })
            .collect();
        let mut out = Json::object(vec![("type", Json::str("object")), ("properties", Json::new(crate::json::Value::Object(properties)))]);
        let required: Vec<Json> = self.params.iter().filter(|p| p.required).map(|p| Json::str(&p.name)).collect();
        if !required.is_empty() {
            out.put("required", Json::array(required));
        }
        out.put("additionalProperties", Json::bool(false));
        out
    }
}

fn schema(shape: &Shape) -> Json {
    let ty = |t: &str| Json::object(vec![("type", Json::str(t))]);
    let point = |max: f64| {
        Json::object(vec![
            ("type", Json::str("array")),
            ("items", ty("number")),
            ("minItems", Json::num(2.0)),
            ("maxItems", Json::num(max)),
        ])
    };
    match shape {
        Shape::String => ty("string"),
        Shape::Number => ty("number"),
        Shape::Integer => ty("integer"),
        Shape::Boolean => ty("boolean"),
        Shape::OneOf(values) => Json::object(vec![
            ("type", Json::str("string")),
            ("enum", Json::array(values.iter().map(Json::str).collect())),
        ]),
        Shape::Point => point(2.0),
        Shape::Path => Json::object(vec![("type", Json::str("array")), ("items", point(4.0))]),
        Shape::Polygon => {
            Json::object(vec![("type", Json::str("array")), ("items", point(2.0)), ("minItems", Json::num(3.0))])
        }
        Shape::Spans => Json::object(vec![("type", Json::str("array")), ("items", point(2.0))]),
        Shape::Strings => Json::object(vec![("type", Json::str("array")), ("items", Json::object(vec![("type", Json::str("string"))]))]),
        Shape::Coast => {
            let point = Json::object(vec![("type", Json::str("array")), ("minItems", Json::num(3.0)), ("maxItems", Json::num(4.0))]);
            Json::object(vec![("type", Json::str("array")), ("items", point), ("minItems", Json::num(3.0))])
        }
        Shape::Sectors => {
            let row = Json::object(vec![("type", Json::str("array")), ("minItems", Json::num(3.0)), ("maxItems", Json::num(4.0))]);
            Json::object(vec![("type", Json::str("array")), ("items", row)])
        }
        Shape::NullableNumber => Json::object(vec![("type", Json::array(vec![Json::str("number"), Json::str("null")]))]),
        Shape::NullableNumbers => Json::object(vec![("type", Json::array(vec![Json::str("array"), Json::str("null")])), ("items", ty("number"))]),
        Shape::NullableString => Json::object(vec![("type", Json::array(vec![Json::str("string"), Json::str("null")]))]),
        Shape::Banks => {
            let n = |d: &str| Json::object(vec![("type", Json::str("number")), ("description", Json::str(d))]);
            let props = Json::object(vec![
                ("freeboard", n("Crest above the water, metres.")),
                ("crest", n("Crest width, metres.")),
                ("slope", n("Land side, 1:n.")),
                ("inner", n("Water side, 1:n.")),
                ("sides", Json::object(vec![("type", Json::str("string")), ("enum", Json::array(["both", "left", "right"].map(Json::str).to_vec()))])),
            ]);
            Json::object(vec![("type", Json::array(vec![Json::str("object"), Json::str("null")])), ("properties", props), ("additionalProperties", Json::bool(false))])
        }
        Shape::Pick => Json::object(vec![("type", Json::array(vec![Json::str("integer"), Json::str("string")]))]),
        Shape::Edits => {
            let edit = Json::object(vec![
                ("type", Json::str("object")),
                ("properties", Json::object(vec![("command", ty("string")), ("args", ty("object"))])),
                ("required", Json::array(vec![Json::str("command")])),
            ]);
            Json::object(vec![("type", Json::str("array")), ("items", edit)])
        }
    }
}

pub fn named(name: &str) -> Option<&'static Command> {
    let kebab = name.replace('_', "-");
    all().iter().find(|c| c.name == kebab)
}

pub fn all() -> &'static [Command] {
    static ALL: OnceLock<Vec<Command>> = OnceLock::new();
    ALL.get_or_init(|| crate::command_table::table())
}

pub fn p(name: &str, shape: Shape, summary: &str) -> Param {
    Param { name: name.into(), shape, summary: summary.into(), required: false }
}

pub fn req(name: &str, shape: Shape, summary: &str) -> Param {
    Param { required: true, ..p(name, shape, summary) }
}

pub fn command(name: &str, kind: Kind, summary: &str, params: Vec<Param>) -> Command {
    Command { name: name.into(), kind, summary: summary.into(), params }
}

pub fn one_of(values: &[&str]) -> Shape {
    Shape::OneOf(values.iter().map(|s| s.to_string()).collect())
}
