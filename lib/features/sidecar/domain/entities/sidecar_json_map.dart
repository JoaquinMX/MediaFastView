/// Shared JSON map-shape helper for sidecar entity decoders.
///
/// Returns [map] unchanged when it is already keyed by strings, avoiding a
/// copy. Other map implementations are eagerly converted with the same
/// observable result as `Map.from`.
///
/// Read-only contract: the by-reference fast path aliases the decoder's
/// input map. Callers must not mutate the returned map, must not store it
/// on an entity, and must only use it for the duration of the enclosing
/// fromJson call; every current caller copies scalars/lists out while
/// building entities.
Map<String, dynamic> asStringKeyedMap(Map map) =>
    map is Map<String, dynamic> ? map : Map<String, dynamic>.from(map);
