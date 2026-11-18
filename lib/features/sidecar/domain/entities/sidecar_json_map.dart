/// Shared JSON map-shape helper for sidecar entity decoders.
///
/// Returns [map] unchanged when it is already keyed by strings, avoiding a
/// copy. Other map implementations are eagerly converted with the same
/// observable result as `Map.from`.
///
/// Read-only contract: the by-reference fast path aliases the decoder's
/// input map. Callers must not mutate the returned map; every current
/// caller only reads from it while building entities.
Map<String, dynamic> asStringKeyedMap(Map map) =>
    map is Map<String, dynamic> ? map : Map<String, dynamic>.from(map);
