/// Shared JSON map-shape helper for sidecar entity decoders.
///
/// Returns [map] unchanged when it is already keyed by strings, avoiding a
/// copy. Other map implementations are eagerly converted with the same
/// observable result as `Map.from`.
Map<String, dynamic> asStringKeyedMap(Map map) =>
    map is Map<String, dynamic> ? map : Map<String, dynamic>.from(map);
