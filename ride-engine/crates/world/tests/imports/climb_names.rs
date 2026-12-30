//! Imported routes and their climbs named from the map, as the classics are named (ZephyrKit's former
//! `ClimbNamesTests`).
use world::import::climb_names::{self, cote, Feature, Language, UNNAMED};

fn feature(name: &str, x: f64, y: f64) -> Feature {
    Feature { name: name.into(), x, y }
}

fn named(v: &[&str]) -> Vec<Option<String>> {
    v.iter().map(|s| Some(s.to_string())).collect()
}

#[test]
fn a_climb_is_named_after_the_peak_at_its_top_else_the_place_it_climbs_to() {
    let peaks = [feature("Côte d'Ereffe", 0.0, 500.0)];
    let places = [feature("Bellaire", 100.0, 0.0), feature("Ahin", 5000.0, 0.0)];
    let tops = [(0.0, 0.0), (3000.0, 0.0), (3100.0, 0.0), (20000.0, 0.0)];
    // A peak within 600 m first, else the nearest place within 2.5 km; one already taken is numbered; none far off.
    let mut want = named(&["Côte d'Ereffe", "Côte d'Ahin", "Côte d'Ahin 2"]);
    want.push(None);
    assert_eq!(climb_names::climbs(&tops, &peaks, &places, Language::French), want);
    assert_eq!(climb_names::climbs(&[(100.0, -700.0)], &peaks, &places, Language::French), named(&["Côte de Bellaire"]));
}

#[test]
fn the_french_article_folds_into_the_places_name() {
    assert_eq!(cote("Bellaire"), "Côte de Bellaire");
    assert_eq!(cote("Ahin"), "Côte d'Ahin");
    assert_eq!(cote("Le Tilleul"), "Côte du Tilleul");
    assert_eq!(cote("La Sarte"), "Côte de la Sarte");
    assert_eq!(cote("Les Forges"), "Côte des Forges");
}

#[test]
fn a_route_is_named_after_the_town_it_starts_from() {
    assert_eq!(climb_names::route(Some("Huy"), true), "Huy loop");
    assert_eq!(climb_names::route(Some("Huy"), false), "Huy");
    assert_eq!(climb_names::route(None, true), UNNAMED);
}

#[test]
fn climbs_are_named_in_the_local_language() {
    use Language::*;
    // Where the route starts picks the language, the classics' regions on either side of their borders.
    type Places = &'static [(&'static str, f64, f64)];
    let starts: [(Language, Places); 8] = [
        (French, &[("Huy", 50.52, 5.24), ("Mouscron", 50.74, 3.21), ("Brussels", 50.85, 4.35), ("Wiltz", 49.97, 5.93),
                   ("Alpe d'Huez", 45.09, 6.07), ("Lausanne", 46.52, 6.63), ("Strasbourg", 48.58, 7.75), ("Montréal", 45.50, -73.57)]),
        (Dutch, &[("Kemmel", 50.78, 2.83), ("Geraardsbergen", 50.77, 3.88), ("Valkenburg", 50.86, 5.83)]),
        (German, &[("Zürich", 47.37, 8.54), ("Bolzano", 46.60, 11.35), ("Prad am Stilfserjoch", 46.62, 10.59),
                   ("Kitzbühel", 47.45, 12.39), ("Feldberg", 47.87, 8.00)]),
        (Italian, &[("Lugano", 46.00, 8.95), ("Sanremo", 43.82, 7.78)]),
        (Spanish, &[("Angliru", 43.22, -5.94), ("Teide", 28.27, -16.64)]),
        (Catalan, &[("Montserrat", 41.60, 1.83), ("Sóller", 39.77, 2.71)]),
        (Portuguese, &[("Senhora da Graça", 41.42, -7.91)]),
        (English, &[("Box Hill", 51.25, -0.32)]),
    ];
    for (language, places) in starts {
        for &(place, lat, lon) in places {
            assert_eq!(Language::at(lat, lon), language, "{place}");
        }
    }
    assert_eq!(Dutch.climb_to("Kemmel"), "Kemmelberg");
    assert_eq!(Dutch.climb_to("Kluisberg"), "Kluisberg");
    assert_eq!(Italian.climb_to("Il Poggio"), "Salita del Poggio");
    assert_eq!(Italian.climb_to("Arco"), "Salita di Arco");
    assert_eq!(Spanish.climb_to("La Cruz"), "Alto de la Cruz");
    assert_eq!(Catalan.climb_to("La Rabassa"), "Alt de la Rabassa");
    assert_eq!(German.climb_to("Kirchberg"), "Anstieg nach Kirchberg");
    assert_eq!(English.climb_to("Box"), "Box Hill");
    assert_eq!(Portuguese.climb_to("Graça"), "Subida a Graça");
    let places = [feature("Kemmel", 0.0, 0.0)];
    assert_eq!(climb_names::climbs(&[(0.0, 100.0)], &[], &places, Dutch), named(&["Kemmelberg"]));
}
