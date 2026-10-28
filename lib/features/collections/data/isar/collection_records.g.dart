// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'collection_records.dart';

// **************************************************************************
// IsarCollectionGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionRecordCollection on Isar {
  IsarCollection<CollectionRecord> get collectionRecords => this.collection();
}

const CollectionRecordSchema = CollectionSchema(
  name: r'CollectionRecord',
  id: -6201488384579809025,
  properties: {
    r'collectionId': PropertySchema(
      id: 0,
      name: r'collectionId',
      type: IsarType.string,
    ),
    r'coverAssetId': PropertySchema(
      id: 1,
      name: r'coverAssetId',
      type: IsarType.string,
    ),
    r'coverFaceAnchorId': PropertySchema(
      id: 2,
      name: r'coverFaceAnchorId',
      type: IsarType.string,
    ),
    r'createdAt': PropertySchema(
      id: 3,
      name: r'createdAt',
      type: IsarType.dateTime,
    ),
    r'isInitializingSubjectCandidates': PropertySchema(
      id: 4,
      name: r'isInitializingSubjectCandidates',
      type: IsarType.bool,
    ),
    r'kind': PropertySchema(
      id: 5,
      name: r'kind',
      type: IsarType.string,
      enumMap: _CollectionRecordkindEnumValueMap,
    ),
    r'minimumStrongFiles': PropertySchema(
      id: 6,
      name: r'minimumStrongFiles',
      type: IsarType.long,
    ),
    r'name': PropertySchema(
      id: 7,
      name: r'name',
      type: IsarType.string,
    ),
    r'possibleConfidence': PropertySchema(
      id: 8,
      name: r'possibleConfidence',
      type: IsarType.double,
    ),
    r'profileId': PropertySchema(
      id: 9,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'strongConfidence': PropertySchema(
      id: 10,
      name: r'strongConfidence',
      type: IsarType.double,
    ),
    r'subjectCandidateBootstrapError': PropertySchema(
      id: 11,
      name: r'subjectCandidateBootstrapError',
      type: IsarType.string,
    ),
    r'subjectCandidateBootstrapRevision': PropertySchema(
      id: 12,
      name: r'subjectCandidateBootstrapRevision',
      type: IsarType.long,
    ),
    r'subjectDirectoryPaths': PropertySchema(
      id: 13,
      name: r'subjectDirectoryPaths',
      type: IsarType.stringList,
    ),
    r'subjectLabel': PropertySchema(
      id: 14,
      name: r'subjectLabel',
      type: IsarType.string,
    ),
    r'updatedAt': PropertySchema(
      id: 15,
      name: r'updatedAt',
      type: IsarType.dateTime,
    )
  },
  estimateSize: _collectionRecordEstimateSize,
  serialize: _collectionRecordSerialize,
  deserialize: _collectionRecordDeserialize,
  deserializeProp: _collectionRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'collectionId': IndexSchema(
      id: -7489395134515229581,
      name: r'collectionId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'collectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId_kind_subjectLabel': IndexSchema(
      id: 6813840779754808235,
      name: r'profileId_kind_subjectLabel',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        ),
        IndexPropertySchema(
          name: r'kind',
          type: IndexType.hash,
          caseSensitive: true,
        ),
        IndexPropertySchema(
          name: r'subjectLabel',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionRecordGetId,
  getLinks: _collectionRecordGetLinks,
  attach: _collectionRecordAttach,
  version: '3.1.0+1',
);

int _collectionRecordEstimateSize(
  CollectionRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.collectionId.length * 3;
  {
    final value = object.coverAssetId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.coverFaceAnchorId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.kind.name.length * 3;
  bytesCount += 3 + object.name.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  {
    final value = object.subjectCandidateBootstrapError;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.subjectDirectoryPaths.length * 3;
  {
    for (var i = 0; i < object.subjectDirectoryPaths.length; i++) {
      final value = object.subjectDirectoryPaths[i];
      bytesCount += value.length * 3;
    }
  }
  {
    final value = object.subjectLabel;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  return bytesCount;
}

void _collectionRecordSerialize(
  CollectionRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.collectionId);
  writer.writeString(offsets[1], object.coverAssetId);
  writer.writeString(offsets[2], object.coverFaceAnchorId);
  writer.writeDateTime(offsets[3], object.createdAt);
  writer.writeBool(offsets[4], object.isInitializingSubjectCandidates);
  writer.writeString(offsets[5], object.kind.name);
  writer.writeLong(offsets[6], object.minimumStrongFiles);
  writer.writeString(offsets[7], object.name);
  writer.writeDouble(offsets[8], object.possibleConfidence);
  writer.writeString(offsets[9], object.profileId);
  writer.writeDouble(offsets[10], object.strongConfidence);
  writer.writeString(offsets[11], object.subjectCandidateBootstrapError);
  writer.writeLong(offsets[12], object.subjectCandidateBootstrapRevision);
  writer.writeStringList(offsets[13], object.subjectDirectoryPaths);
  writer.writeString(offsets[14], object.subjectLabel);
  writer.writeDateTime(offsets[15], object.updatedAt);
}

CollectionRecord _collectionRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionRecord(
    collectionId: reader.readString(offsets[0]),
    coverAssetId: reader.readStringOrNull(offsets[1]),
    coverFaceAnchorId: reader.readStringOrNull(offsets[2]),
    createdAt: reader.readDateTime(offsets[3]),
    isInitializingSubjectCandidates: reader.readBoolOrNull(offsets[4]) ?? false,
    kind: _CollectionRecordkindValueEnumMap[
            reader.readStringOrNull(offsets[5])] ??
        CollectionKind.manual,
    minimumStrongFiles: reader.readLongOrNull(offsets[6]),
    name: reader.readString(offsets[7]),
    possibleConfidence: reader.readDoubleOrNull(offsets[8]),
    profileId: reader.readString(offsets[9]),
    strongConfidence: reader.readDoubleOrNull(offsets[10]),
    subjectCandidateBootstrapError: reader.readStringOrNull(offsets[11]),
    subjectCandidateBootstrapRevision: reader.readLongOrNull(offsets[12]) ?? 0,
    subjectDirectoryPaths:
        reader.readStringList(offsets[13]) ?? const <String>[],
    subjectLabel: reader.readStringOrNull(offsets[14]),
    updatedAt: reader.readDateTime(offsets[15]),
  );
  object.id = id;
  return object;
}

P _collectionRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (reader.readStringOrNull(offset)) as P;
    case 2:
      return (reader.readStringOrNull(offset)) as P;
    case 3:
      return (reader.readDateTime(offset)) as P;
    case 4:
      return (reader.readBoolOrNull(offset) ?? false) as P;
    case 5:
      return (_CollectionRecordkindValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionKind.manual) as P;
    case 6:
      return (reader.readLongOrNull(offset)) as P;
    case 7:
      return (reader.readString(offset)) as P;
    case 8:
      return (reader.readDoubleOrNull(offset)) as P;
    case 9:
      return (reader.readString(offset)) as P;
    case 10:
      return (reader.readDoubleOrNull(offset)) as P;
    case 11:
      return (reader.readStringOrNull(offset)) as P;
    case 12:
      return (reader.readLongOrNull(offset) ?? 0) as P;
    case 13:
      return (reader.readStringList(offset) ?? const <String>[]) as P;
    case 14:
      return (reader.readStringOrNull(offset)) as P;
    case 15:
      return (reader.readDateTime(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionRecordkindEnumValueMap = {
  r'manual': r'manual',
  r'subject': r'subject',
  r'person': r'person',
};
const _CollectionRecordkindValueEnumMap = {
  r'manual': CollectionKind.manual,
  r'subject': CollectionKind.subject,
  r'person': CollectionKind.person,
};

Id _collectionRecordGetId(CollectionRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionRecordGetLinks(CollectionRecord object) {
  return [];
}

void _collectionRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionRecord object) {
  object.id = id;
}

extension CollectionRecordByIndex on IsarCollection<CollectionRecord> {
  Future<CollectionRecord?> getByCollectionId(String collectionId) {
    return getByIndex(r'collectionId', [collectionId]);
  }

  CollectionRecord? getByCollectionIdSync(String collectionId) {
    return getByIndexSync(r'collectionId', [collectionId]);
  }

  Future<bool> deleteByCollectionId(String collectionId) {
    return deleteByIndex(r'collectionId', [collectionId]);
  }

  bool deleteByCollectionIdSync(String collectionId) {
    return deleteByIndexSync(r'collectionId', [collectionId]);
  }

  Future<List<CollectionRecord?>> getAllByCollectionId(
      List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'collectionId', values);
  }

  List<CollectionRecord?> getAllByCollectionIdSync(
      List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'collectionId', values);
  }

  Future<int> deleteAllByCollectionId(List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'collectionId', values);
  }

  int deleteAllByCollectionIdSync(List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'collectionId', values);
  }

  Future<Id> putByCollectionId(CollectionRecord object) {
    return putByIndex(r'collectionId', object);
  }

  Id putByCollectionIdSync(CollectionRecord object, {bool saveLinks = true}) {
    return putByIndexSync(r'collectionId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByCollectionId(List<CollectionRecord> objects) {
    return putAllByIndex(r'collectionId', objects);
  }

  List<Id> putAllByCollectionIdSync(List<CollectionRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'collectionId', objects, saveLinks: saveLinks);
  }
}

extension CollectionRecordQueryWhereSort
    on QueryBuilder<CollectionRecord, CollectionRecord, QWhere> {
  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension CollectionRecordQueryWhere
    on QueryBuilder<CollectionRecord, CollectionRecord, QWhereClause> {
  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause> idEqualTo(
      Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      collectionIdEqualTo(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [collectionId],
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      collectionIdNotEqualTo(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdEqualToAnyKindSubjectLabel(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId_kind_subjectLabel',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdNotEqualToAnyKindSubjectLabel(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdKindEqualToAnySubjectLabel(
          String profileId, CollectionKind kind) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId_kind_subjectLabel',
        value: [profileId, kind],
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdEqualToKindNotEqualToAnySubjectLabel(
          String profileId, CollectionKind kind) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId],
              upper: [profileId, kind],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId, kind],
              includeLower: false,
              upper: [profileId],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId, kind],
              includeLower: false,
              upper: [profileId],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId],
              upper: [profileId, kind],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdKindEqualToSubjectLabelIsNull(
          String profileId, CollectionKind kind) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId_kind_subjectLabel',
        value: [profileId, kind, null],
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdKindEqualToSubjectLabelIsNotNull(
          String profileId, CollectionKind kind) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'profileId_kind_subjectLabel',
        lower: [profileId, kind, null],
        includeLower: false,
        upper: [
          profileId,
          kind,
        ],
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdKindSubjectLabelEqualTo(
          String profileId, CollectionKind kind, String? subjectLabel) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId_kind_subjectLabel',
        value: [profileId, kind, subjectLabel],
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterWhereClause>
      profileIdKindEqualToSubjectLabelNotEqualTo(
          String profileId, CollectionKind kind, String? subjectLabel) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId, kind],
              upper: [profileId, kind, subjectLabel],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId, kind, subjectLabel],
              includeLower: false,
              upper: [profileId, kind],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId, kind, subjectLabel],
              includeLower: false,
              upper: [profileId, kind],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId_kind_subjectLabel',
              lower: [profileId, kind],
              upper: [profileId, kind, subjectLabel],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionRecordQueryFilter
    on QueryBuilder<CollectionRecord, CollectionRecord, QFilterCondition> {
  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'collectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'collectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      collectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'coverAssetId',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'coverAssetId',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'coverAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'coverAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'coverAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'coverAssetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'coverAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'coverAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'coverAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'coverAssetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'coverAssetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverAssetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'coverAssetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'coverFaceAnchorId',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'coverFaceAnchorId',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'coverFaceAnchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'coverFaceAnchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'coverFaceAnchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'coverFaceAnchorId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'coverFaceAnchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'coverFaceAnchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'coverFaceAnchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'coverFaceAnchorId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'coverFaceAnchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      coverFaceAnchorIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'coverFaceAnchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      createdAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'createdAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      isInitializingSubjectCandidatesEqualTo(bool value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'isInitializingSubjectCandidates',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindEqualTo(
    CollectionKind value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindGreaterThan(
    CollectionKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindLessThan(
    CollectionKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindBetween(
    CollectionKind lower,
    CollectionKind upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'kind',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'kind',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      kindIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      minimumStrongFilesIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'minimumStrongFiles',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      minimumStrongFilesIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'minimumStrongFiles',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      minimumStrongFilesEqualTo(int? value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'minimumStrongFiles',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      minimumStrongFilesGreaterThan(
    int? value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'minimumStrongFiles',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      minimumStrongFilesLessThan(
    int? value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'minimumStrongFiles',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      minimumStrongFilesBetween(
    int? lower,
    int? upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'minimumStrongFiles',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'name',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'name',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'name',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      nameIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'name',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      possibleConfidenceIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'possibleConfidence',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      possibleConfidenceIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'possibleConfidence',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      possibleConfidenceEqualTo(
    double? value, {
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'possibleConfidence',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      possibleConfidenceGreaterThan(
    double? value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'possibleConfidence',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      possibleConfidenceLessThan(
    double? value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'possibleConfidence',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      possibleConfidenceBetween(
    double? lower,
    double? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'possibleConfidence',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      strongConfidenceIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'strongConfidence',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      strongConfidenceIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'strongConfidence',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      strongConfidenceEqualTo(
    double? value, {
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'strongConfidence',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      strongConfidenceGreaterThan(
    double? value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'strongConfidence',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      strongConfidenceLessThan(
    double? value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'strongConfidence',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      strongConfidenceBetween(
    double? lower,
    double? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'strongConfidence',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'subjectCandidateBootstrapError',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'subjectCandidateBootstrapError',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectCandidateBootstrapError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'subjectCandidateBootstrapError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'subjectCandidateBootstrapError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'subjectCandidateBootstrapError',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'subjectCandidateBootstrapError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'subjectCandidateBootstrapError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorContains(String value,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'subjectCandidateBootstrapError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorMatches(String pattern,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'subjectCandidateBootstrapError',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectCandidateBootstrapError',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapErrorIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'subjectCandidateBootstrapError',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapRevisionEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectCandidateBootstrapRevision',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapRevisionGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'subjectCandidateBootstrapRevision',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapRevisionLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'subjectCandidateBootstrapRevision',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectCandidateBootstrapRevisionBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'subjectCandidateBootstrapRevision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectDirectoryPaths',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'subjectDirectoryPaths',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'subjectDirectoryPaths',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'subjectDirectoryPaths',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'subjectDirectoryPaths',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'subjectDirectoryPaths',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementContains(String value,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'subjectDirectoryPaths',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementMatches(String pattern,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'subjectDirectoryPaths',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectDirectoryPaths',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsElementIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'subjectDirectoryPaths',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'subjectDirectoryPaths',
        length,
        true,
        length,
        true,
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'subjectDirectoryPaths',
        0,
        true,
        0,
        true,
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'subjectDirectoryPaths',
        0,
        false,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsLengthLessThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'subjectDirectoryPaths',
        0,
        true,
        length,
        include,
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsLengthGreaterThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'subjectDirectoryPaths',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectDirectoryPathsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'subjectDirectoryPaths',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'subjectLabel',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'subjectLabel',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectLabel',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'subjectLabel',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'subjectLabel',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'subjectLabel',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'subjectLabel',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'subjectLabel',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'subjectLabel',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'subjectLabel',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'subjectLabel',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      subjectLabelIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'subjectLabel',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      updatedAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      updatedAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      updatedAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterFilterCondition>
      updatedAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'updatedAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }
}

extension CollectionRecordQueryObject
    on QueryBuilder<CollectionRecord, CollectionRecord, QFilterCondition> {}

extension CollectionRecordQueryLinks
    on QueryBuilder<CollectionRecord, CollectionRecord, QFilterCondition> {}

extension CollectionRecordQuerySortBy
    on QueryBuilder<CollectionRecord, CollectionRecord, QSortBy> {
  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCoverAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverAssetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCoverAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverAssetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCoverFaceAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverFaceAnchorId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCoverFaceAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverFaceAnchorId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByIsInitializingSubjectCandidates() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'isInitializingSubjectCandidates', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByIsInitializingSubjectCandidatesDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'isInitializingSubjectCandidates', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy> sortByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByMinimumStrongFiles() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'minimumStrongFiles', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByMinimumStrongFilesDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'minimumStrongFiles', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy> sortByName() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByNameDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByPossibleConfidence() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'possibleConfidence', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByPossibleConfidenceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'possibleConfidence', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByStrongConfidence() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'strongConfidence', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByStrongConfidenceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'strongConfidence', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortBySubjectCandidateBootstrapError() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapError', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortBySubjectCandidateBootstrapErrorDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapError', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortBySubjectCandidateBootstrapRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapRevision', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortBySubjectCandidateBootstrapRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapRevision', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortBySubjectLabel() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectLabel', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortBySubjectLabelDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectLabel', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      sortByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionRecordQuerySortThenBy
    on QueryBuilder<CollectionRecord, CollectionRecord, QSortThenBy> {
  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCoverAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverAssetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCoverAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverAssetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCoverFaceAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverFaceAnchorId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCoverFaceAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'coverFaceAnchorId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByIsInitializingSubjectCandidates() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'isInitializingSubjectCandidates', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByIsInitializingSubjectCandidatesDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'isInitializingSubjectCandidates', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy> thenByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByMinimumStrongFiles() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'minimumStrongFiles', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByMinimumStrongFilesDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'minimumStrongFiles', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy> thenByName() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByNameDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByPossibleConfidence() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'possibleConfidence', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByPossibleConfidenceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'possibleConfidence', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByStrongConfidence() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'strongConfidence', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByStrongConfidenceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'strongConfidence', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenBySubjectCandidateBootstrapError() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapError', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenBySubjectCandidateBootstrapErrorDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapError', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenBySubjectCandidateBootstrapRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapRevision', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenBySubjectCandidateBootstrapRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectCandidateBootstrapRevision', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenBySubjectLabel() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectLabel', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenBySubjectLabelDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'subjectLabel', Sort.desc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QAfterSortBy>
      thenByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionRecordQueryWhereDistinct
    on QueryBuilder<CollectionRecord, CollectionRecord, QDistinct> {
  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'collectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByCoverAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'coverAssetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByCoverFaceAnchorId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'coverFaceAnchorId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'createdAt');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByIsInitializingSubjectCandidates() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'isInitializingSubjectCandidates');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct> distinctByKind(
      {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'kind', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByMinimumStrongFiles() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'minimumStrongFiles');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct> distinctByName(
      {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'name', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByPossibleConfidence() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'possibleConfidence');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByStrongConfidence() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'strongConfidence');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctBySubjectCandidateBootstrapError({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'subjectCandidateBootstrapError',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctBySubjectCandidateBootstrapRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'subjectCandidateBootstrapRevision');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctBySubjectDirectoryPaths() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'subjectDirectoryPaths');
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctBySubjectLabel({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'subjectLabel', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionRecord, CollectionRecord, QDistinct>
      distinctByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'updatedAt');
    });
  }
}

extension CollectionRecordQueryProperty
    on QueryBuilder<CollectionRecord, CollectionRecord, QQueryProperty> {
  QueryBuilder<CollectionRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionRecord, String, QQueryOperations>
      collectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'collectionId');
    });
  }

  QueryBuilder<CollectionRecord, String?, QQueryOperations>
      coverAssetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'coverAssetId');
    });
  }

  QueryBuilder<CollectionRecord, String?, QQueryOperations>
      coverFaceAnchorIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'coverFaceAnchorId');
    });
  }

  QueryBuilder<CollectionRecord, DateTime, QQueryOperations>
      createdAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'createdAt');
    });
  }

  QueryBuilder<CollectionRecord, bool, QQueryOperations>
      isInitializingSubjectCandidatesProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'isInitializingSubjectCandidates');
    });
  }

  QueryBuilder<CollectionRecord, CollectionKind, QQueryOperations>
      kindProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'kind');
    });
  }

  QueryBuilder<CollectionRecord, int?, QQueryOperations>
      minimumStrongFilesProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'minimumStrongFiles');
    });
  }

  QueryBuilder<CollectionRecord, String, QQueryOperations> nameProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'name');
    });
  }

  QueryBuilder<CollectionRecord, double?, QQueryOperations>
      possibleConfidenceProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'possibleConfidence');
    });
  }

  QueryBuilder<CollectionRecord, String, QQueryOperations> profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<CollectionRecord, double?, QQueryOperations>
      strongConfidenceProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'strongConfidence');
    });
  }

  QueryBuilder<CollectionRecord, String?, QQueryOperations>
      subjectCandidateBootstrapErrorProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'subjectCandidateBootstrapError');
    });
  }

  QueryBuilder<CollectionRecord, int, QQueryOperations>
      subjectCandidateBootstrapRevisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'subjectCandidateBootstrapRevision');
    });
  }

  QueryBuilder<CollectionRecord, List<String>, QQueryOperations>
      subjectDirectoryPathsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'subjectDirectoryPaths');
    });
  }

  QueryBuilder<CollectionRecord, String?, QQueryOperations>
      subjectLabelProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'subjectLabel');
    });
  }

  QueryBuilder<CollectionRecord, DateTime, QQueryOperations>
      updatedAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'updatedAt');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetSubjectCandidateBootstrapRecordCollection on Isar {
  IsarCollection<SubjectCandidateBootstrapRecord>
      get subjectCandidateBootstrapRecords => this.collection();
}

const SubjectCandidateBootstrapRecordSchema = CollectionSchema(
  name: r'SubjectCandidateBootstrapRecord',
  id: 6665255506680394257,
  properties: {
    r'afterAssetId': PropertySchema(
      id: 0,
      name: r'afterAssetId',
      type: IsarType.string,
    ),
    r'collectionId': PropertySchema(
      id: 1,
      name: r'collectionId',
      type: IsarType.string,
    ),
    r'profileId': PropertySchema(
      id: 2,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'recipe': PropertySchema(
      id: 3,
      name: r'recipe',
      type: IsarType.string,
    ),
    r'rootScopeKey': PropertySchema(
      id: 4,
      name: r'rootScopeKey',
      type: IsarType.string,
    )
  },
  estimateSize: _subjectCandidateBootstrapRecordEstimateSize,
  serialize: _subjectCandidateBootstrapRecordSerialize,
  deserialize: _subjectCandidateBootstrapRecordDeserialize,
  deserializeProp: _subjectCandidateBootstrapRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'collectionId': IndexSchema(
      id: -7489395134515229581,
      name: r'collectionId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'collectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _subjectCandidateBootstrapRecordGetId,
  getLinks: _subjectCandidateBootstrapRecordGetLinks,
  attach: _subjectCandidateBootstrapRecordAttach,
  version: '3.1.0+1',
);

int _subjectCandidateBootstrapRecordEstimateSize(
  SubjectCandidateBootstrapRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  {
    final value = object.afterAssetId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.collectionId.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  bytesCount += 3 + object.recipe.length * 3;
  bytesCount += 3 + object.rootScopeKey.length * 3;
  return bytesCount;
}

void _subjectCandidateBootstrapRecordSerialize(
  SubjectCandidateBootstrapRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.afterAssetId);
  writer.writeString(offsets[1], object.collectionId);
  writer.writeString(offsets[2], object.profileId);
  writer.writeString(offsets[3], object.recipe);
  writer.writeString(offsets[4], object.rootScopeKey);
}

SubjectCandidateBootstrapRecord _subjectCandidateBootstrapRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = SubjectCandidateBootstrapRecord(
    afterAssetId: reader.readStringOrNull(offsets[0]),
    collectionId: reader.readString(offsets[1]),
    profileId: reader.readString(offsets[2]),
    recipe: reader.readString(offsets[3]),
    rootScopeKey: reader.readString(offsets[4]),
  );
  object.id = id;
  return object;
}

P _subjectCandidateBootstrapRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readStringOrNull(offset)) as P;
    case 1:
      return (reader.readString(offset)) as P;
    case 2:
      return (reader.readString(offset)) as P;
    case 3:
      return (reader.readString(offset)) as P;
    case 4:
      return (reader.readString(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

Id _subjectCandidateBootstrapRecordGetId(
    SubjectCandidateBootstrapRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _subjectCandidateBootstrapRecordGetLinks(
    SubjectCandidateBootstrapRecord object) {
  return [];
}

void _subjectCandidateBootstrapRecordAttach(IsarCollection<dynamic> col, Id id,
    SubjectCandidateBootstrapRecord object) {
  object.id = id;
}

extension SubjectCandidateBootstrapRecordByIndex
    on IsarCollection<SubjectCandidateBootstrapRecord> {
  Future<SubjectCandidateBootstrapRecord?> getByCollectionId(
      String collectionId) {
    return getByIndex(r'collectionId', [collectionId]);
  }

  SubjectCandidateBootstrapRecord? getByCollectionIdSync(String collectionId) {
    return getByIndexSync(r'collectionId', [collectionId]);
  }

  Future<bool> deleteByCollectionId(String collectionId) {
    return deleteByIndex(r'collectionId', [collectionId]);
  }

  bool deleteByCollectionIdSync(String collectionId) {
    return deleteByIndexSync(r'collectionId', [collectionId]);
  }

  Future<List<SubjectCandidateBootstrapRecord?>> getAllByCollectionId(
      List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'collectionId', values);
  }

  List<SubjectCandidateBootstrapRecord?> getAllByCollectionIdSync(
      List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'collectionId', values);
  }

  Future<int> deleteAllByCollectionId(List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'collectionId', values);
  }

  int deleteAllByCollectionIdSync(List<String> collectionIdValues) {
    final values = collectionIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'collectionId', values);
  }

  Future<Id> putByCollectionId(SubjectCandidateBootstrapRecord object) {
    return putByIndex(r'collectionId', object);
  }

  Id putByCollectionIdSync(SubjectCandidateBootstrapRecord object,
      {bool saveLinks = true}) {
    return putByIndexSync(r'collectionId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByCollectionId(
      List<SubjectCandidateBootstrapRecord> objects) {
    return putAllByIndex(r'collectionId', objects);
  }

  List<Id> putAllByCollectionIdSync(
      List<SubjectCandidateBootstrapRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'collectionId', objects, saveLinks: saveLinks);
  }
}

extension SubjectCandidateBootstrapRecordQueryWhereSort on QueryBuilder<
    SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord, QWhere> {
  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension SubjectCandidateBootstrapRecordQueryWhere on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QWhereClause> {
  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> collectionIdEqualTo(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [collectionId],
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> collectionIdNotEqualTo(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterWhereClause> profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }
}

extension SubjectCandidateBootstrapRecordQueryFilter on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QFilterCondition> {
  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'afterAssetId',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'afterAssetId',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'afterAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'afterAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'afterAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'afterAssetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'afterAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'afterAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      afterAssetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'afterAssetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      afterAssetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'afterAssetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'afterAssetId',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> afterAssetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'afterAssetId',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'collectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      collectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      collectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'collectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> collectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'recipe',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      recipeContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      recipeMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'recipe',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'recipe',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> recipeIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'recipe',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'rootScopeKey',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'rootScopeKey',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'rootScopeKey',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'rootScopeKey',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'rootScopeKey',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'rootScopeKey',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      rootScopeKeyContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'rootScopeKey',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
          QAfterFilterCondition>
      rootScopeKeyMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'rootScopeKey',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'rootScopeKey',
        value: '',
      ));
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterFilterCondition> rootScopeKeyIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'rootScopeKey',
        value: '',
      ));
    });
  }
}

extension SubjectCandidateBootstrapRecordQueryObject on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QFilterCondition> {}

extension SubjectCandidateBootstrapRecordQueryLinks on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QFilterCondition> {}

extension SubjectCandidateBootstrapRecordQuerySortBy on QueryBuilder<
    SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord, QSortBy> {
  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByAfterAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'afterAssetId', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByAfterAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'afterAssetId', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByRecipe() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByRecipeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByRootScopeKey() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'rootScopeKey', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> sortByRootScopeKeyDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'rootScopeKey', Sort.desc);
    });
  }
}

extension SubjectCandidateBootstrapRecordQuerySortThenBy on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QSortThenBy> {
  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByAfterAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'afterAssetId', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByAfterAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'afterAssetId', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByRecipe() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByRecipeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.desc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByRootScopeKey() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'rootScopeKey', Sort.asc);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QAfterSortBy> thenByRootScopeKeyDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'rootScopeKey', Sort.desc);
    });
  }
}

extension SubjectCandidateBootstrapRecordQueryWhereDistinct on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QDistinct> {
  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QDistinct> distinctByAfterAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'afterAssetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QDistinct> distinctByCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'collectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QDistinct> distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QDistinct> distinctByRecipe({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'recipe', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, SubjectCandidateBootstrapRecord,
      QDistinct> distinctByRootScopeKey({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'rootScopeKey', caseSensitive: caseSensitive);
    });
  }
}

extension SubjectCandidateBootstrapRecordQueryProperty on QueryBuilder<
    SubjectCandidateBootstrapRecord,
    SubjectCandidateBootstrapRecord,
    QQueryProperty> {
  QueryBuilder<SubjectCandidateBootstrapRecord, int, QQueryOperations>
      idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, String?, QQueryOperations>
      afterAssetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'afterAssetId');
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, String, QQueryOperations>
      collectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'collectionId');
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, String, QQueryOperations>
      recipeProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'recipe');
    });
  }

  QueryBuilder<SubjectCandidateBootstrapRecord, String, QQueryOperations>
      rootScopeKeyProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'rootScopeKey');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionAssetRecordCollection on Isar {
  IsarCollection<CollectionAssetRecord> get collectionAssetRecords =>
      this.collection();
}

const CollectionAssetRecordSchema = CollectionSchema(
  name: r'CollectionAssetRecord',
  id: -1088492529194013662,
  properties: {
    r'assetId': PropertySchema(
      id: 0,
      name: r'assetId',
      type: IsarType.string,
    ),
    r'availability': PropertySchema(
      id: 1,
      name: r'availability',
      type: IsarType.string,
      enumMap: _CollectionAssetRecordavailabilityEnumValueMap,
    ),
    r'bookmarkData': PropertySchema(
      id: 2,
      name: r'bookmarkData',
      type: IsarType.string,
    ),
    r'directoryId': PropertySchema(
      id: 3,
      name: r'directoryId',
      type: IsarType.string,
    ),
    r'lastModified': PropertySchema(
      id: 4,
      name: r'lastModified',
      type: IsarType.dateTime,
    ),
    r'lastObservedAt': PropertySchema(
      id: 5,
      name: r'lastObservedAt',
      type: IsarType.dateTime,
    ),
    r'mediaId': PropertySchema(
      id: 6,
      name: r'mediaId',
      type: IsarType.string,
    ),
    r'name': PropertySchema(
      id: 7,
      name: r'name',
      type: IsarType.string,
    ),
    r'path': PropertySchema(
      id: 8,
      name: r'path',
      type: IsarType.string,
    ),
    r'profileId': PropertySchema(
      id: 9,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'revision': PropertySchema(
      id: 10,
      name: r'revision',
      type: IsarType.string,
    ),
    r'size': PropertySchema(
      id: 11,
      name: r'size',
      type: IsarType.long,
    ),
    r'tagIds': PropertySchema(
      id: 12,
      name: r'tagIds',
      type: IsarType.stringList,
    ),
    r'type': PropertySchema(
      id: 13,
      name: r'type',
      type: IsarType.string,
      enumMap: _CollectionAssetRecordtypeEnumValueMap,
    )
  },
  estimateSize: _collectionAssetRecordEstimateSize,
  serialize: _collectionAssetRecordSerialize,
  deserialize: _collectionAssetRecordDeserialize,
  deserializeProp: _collectionAssetRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'assetId': IndexSchema(
      id: 174362542210192109,
      name: r'assetId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'mediaId': IndexSchema(
      id: -8001372983137409759,
      name: r'mediaId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'mediaId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'path': IndexSchema(
      id: 8756705481922369689,
      name: r'path',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'path',
          type: IndexType.value,
          caseSensitive: false,
        )
      ],
    ),
    r'tagIds': IndexSchema(
      id: 4953378336043540110,
      name: r'tagIds',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'tagIds',
          type: IndexType.hashElements,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionAssetRecordGetId,
  getLinks: _collectionAssetRecordGetLinks,
  attach: _collectionAssetRecordAttach,
  version: '3.1.0+1',
);

int _collectionAssetRecordEstimateSize(
  CollectionAssetRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.assetId.length * 3;
  bytesCount += 3 + object.availability.name.length * 3;
  {
    final value = object.bookmarkData;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.directoryId.length * 3;
  bytesCount += 3 + object.mediaId.length * 3;
  bytesCount += 3 + object.name.length * 3;
  bytesCount += 3 + object.path.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  bytesCount += 3 + object.revision.length * 3;
  bytesCount += 3 + object.tagIds.length * 3;
  {
    for (var i = 0; i < object.tagIds.length; i++) {
      final value = object.tagIds[i];
      bytesCount += value.length * 3;
    }
  }
  bytesCount += 3 + object.type.name.length * 3;
  return bytesCount;
}

void _collectionAssetRecordSerialize(
  CollectionAssetRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.assetId);
  writer.writeString(offsets[1], object.availability.name);
  writer.writeString(offsets[2], object.bookmarkData);
  writer.writeString(offsets[3], object.directoryId);
  writer.writeDateTime(offsets[4], object.lastModified);
  writer.writeDateTime(offsets[5], object.lastObservedAt);
  writer.writeString(offsets[6], object.mediaId);
  writer.writeString(offsets[7], object.name);
  writer.writeString(offsets[8], object.path);
  writer.writeString(offsets[9], object.profileId);
  writer.writeString(offsets[10], object.revision);
  writer.writeLong(offsets[11], object.size);
  writer.writeStringList(offsets[12], object.tagIds);
  writer.writeString(offsets[13], object.type.name);
}

CollectionAssetRecord _collectionAssetRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionAssetRecord(
    assetId: reader.readString(offsets[0]),
    availability: _CollectionAssetRecordavailabilityValueEnumMap[
            reader.readStringOrNull(offsets[1])] ??
        CollectionAssetAvailability.available,
    bookmarkData: reader.readStringOrNull(offsets[2]),
    directoryId: reader.readString(offsets[3]),
    lastModified: reader.readDateTime(offsets[4]),
    lastObservedAt: reader.readDateTime(offsets[5]),
    mediaId: reader.readString(offsets[6]),
    name: reader.readString(offsets[7]),
    path: reader.readString(offsets[8]),
    profileId: reader.readString(offsets[9]),
    revision: reader.readString(offsets[10]),
    size: reader.readLong(offsets[11]),
    tagIds: reader.readStringList(offsets[12]) ?? [],
    type: _CollectionAssetRecordtypeValueEnumMap[
            reader.readStringOrNull(offsets[13])] ??
        MediaType.image,
  );
  object.id = id;
  return object;
}

P _collectionAssetRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (_CollectionAssetRecordavailabilityValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionAssetAvailability.available) as P;
    case 2:
      return (reader.readStringOrNull(offset)) as P;
    case 3:
      return (reader.readString(offset)) as P;
    case 4:
      return (reader.readDateTime(offset)) as P;
    case 5:
      return (reader.readDateTime(offset)) as P;
    case 6:
      return (reader.readString(offset)) as P;
    case 7:
      return (reader.readString(offset)) as P;
    case 8:
      return (reader.readString(offset)) as P;
    case 9:
      return (reader.readString(offset)) as P;
    case 10:
      return (reader.readString(offset)) as P;
    case 11:
      return (reader.readLong(offset)) as P;
    case 12:
      return (reader.readStringList(offset) ?? []) as P;
    case 13:
      return (_CollectionAssetRecordtypeValueEnumMap[
              reader.readStringOrNull(offset)] ??
          MediaType.image) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionAssetRecordavailabilityEnumValueMap = {
  r'available': r'available',
  r'missing': r'missing',
  r'accessDenied': r'accessDenied',
};
const _CollectionAssetRecordavailabilityValueEnumMap = {
  r'available': CollectionAssetAvailability.available,
  r'missing': CollectionAssetAvailability.missing,
  r'accessDenied': CollectionAssetAvailability.accessDenied,
};
const _CollectionAssetRecordtypeEnumValueMap = {
  r'image': r'image',
  r'video': r'video',
  r'text': r'text',
  r'directory': r'directory',
  r'audio': r'audio',
};
const _CollectionAssetRecordtypeValueEnumMap = {
  r'image': MediaType.image,
  r'video': MediaType.video,
  r'text': MediaType.text,
  r'directory': MediaType.directory,
  r'audio': MediaType.audio,
};

Id _collectionAssetRecordGetId(CollectionAssetRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionAssetRecordGetLinks(
    CollectionAssetRecord object) {
  return [];
}

void _collectionAssetRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionAssetRecord object) {
  object.id = id;
}

extension CollectionAssetRecordByIndex
    on IsarCollection<CollectionAssetRecord> {
  Future<CollectionAssetRecord?> getByAssetId(String assetId) {
    return getByIndex(r'assetId', [assetId]);
  }

  CollectionAssetRecord? getByAssetIdSync(String assetId) {
    return getByIndexSync(r'assetId', [assetId]);
  }

  Future<bool> deleteByAssetId(String assetId) {
    return deleteByIndex(r'assetId', [assetId]);
  }

  bool deleteByAssetIdSync(String assetId) {
    return deleteByIndexSync(r'assetId', [assetId]);
  }

  Future<List<CollectionAssetRecord?>> getAllByAssetId(
      List<String> assetIdValues) {
    final values = assetIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'assetId', values);
  }

  List<CollectionAssetRecord?> getAllByAssetIdSync(List<String> assetIdValues) {
    final values = assetIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'assetId', values);
  }

  Future<int> deleteAllByAssetId(List<String> assetIdValues) {
    final values = assetIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'assetId', values);
  }

  int deleteAllByAssetIdSync(List<String> assetIdValues) {
    final values = assetIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'assetId', values);
  }

  Future<Id> putByAssetId(CollectionAssetRecord object) {
    return putByIndex(r'assetId', object);
  }

  Id putByAssetIdSync(CollectionAssetRecord object, {bool saveLinks = true}) {
    return putByIndexSync(r'assetId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByAssetId(List<CollectionAssetRecord> objects) {
    return putAllByIndex(r'assetId', objects);
  }

  List<Id> putAllByAssetIdSync(List<CollectionAssetRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'assetId', objects, saveLinks: saveLinks);
  }
}

extension CollectionAssetRecordQueryWhereSort
    on QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QWhere> {
  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhere>
      anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhere>
      anyPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        const IndexWhereClause.any(indexName: r'path'),
      );
    });
  }
}

extension CollectionAssetRecordQueryWhere on QueryBuilder<CollectionAssetRecord,
    CollectionAssetRecord, QWhereClause> {
  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      assetIdEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [assetId],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      assetIdNotEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      mediaIdEqualTo(String mediaId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'mediaId',
        value: [mediaId],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      mediaIdNotEqualTo(String mediaId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [],
              upper: [mediaId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [mediaId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [mediaId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [],
              upper: [mediaId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathEqualTo(String path) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'path',
        value: [path],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathNotEqualTo(String path) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'path',
              lower: [],
              upper: [path],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'path',
              lower: [path],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'path',
              lower: [path],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'path',
              lower: [],
              upper: [path],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathGreaterThan(
    String path, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'path',
        lower: [path],
        includeLower: include,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathLessThan(
    String path, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'path',
        lower: [],
        upper: [path],
        includeUpper: include,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathBetween(
    String lowerPath,
    String upperPath, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'path',
        lower: [lowerPath],
        includeLower: includeLower,
        upper: [upperPath],
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathStartsWith(String PathPrefix) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'path',
        lower: [PathPrefix],
        upper: ['$PathPrefix\u{FFFFF}'],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'path',
        value: [''],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      pathIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.lessThan(
              indexName: r'path',
              upper: [''],
            ))
            .addWhereClause(IndexWhereClause.greaterThan(
              indexName: r'path',
              lower: [''],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.greaterThan(
              indexName: r'path',
              lower: [''],
            ))
            .addWhereClause(IndexWhereClause.lessThan(
              indexName: r'path',
              upper: [''],
            ));
      }
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      tagIdsElementEqualTo(String tagIdsElement) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'tagIds',
        value: [tagIdsElement],
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterWhereClause>
      tagIdsElementNotEqualTo(String tagIdsElement) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'tagIds',
              lower: [],
              upper: [tagIdsElement],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'tagIds',
              lower: [tagIdsElement],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'tagIds',
              lower: [tagIdsElement],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'tagIds',
              lower: [],
              upper: [tagIdsElement],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionAssetRecordQueryFilter on QueryBuilder<
    CollectionAssetRecord, CollectionAssetRecord, QFilterCondition> {
  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      assetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      assetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'assetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityEqualTo(
    CollectionAssetAvailability value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityGreaterThan(
    CollectionAssetAvailability value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityLessThan(
    CollectionAssetAvailability value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityBetween(
    CollectionAssetAvailability lower,
    CollectionAssetAvailability upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'availability',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      availabilityContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      availabilityMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'availability',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'availability',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> availabilityIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'availability',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'bookmarkData',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'bookmarkData',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'bookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'bookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'bookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'bookmarkData',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'bookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'bookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      bookmarkDataContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'bookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      bookmarkDataMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'bookmarkData',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'bookmarkData',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> bookmarkDataIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'bookmarkData',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'directoryId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'directoryId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'directoryId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'directoryId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'directoryId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'directoryId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      directoryIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'directoryId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      directoryIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'directoryId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'directoryId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> directoryIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'directoryId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastModifiedEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'lastModified',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastModifiedGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'lastModified',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastModifiedLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'lastModified',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastModifiedBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'lastModified',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastObservedAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'lastObservedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastObservedAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'lastObservedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastObservedAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'lastObservedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> lastObservedAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'lastObservedAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'mediaId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      mediaIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      mediaIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'mediaId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'mediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> mediaIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'mediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'name',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      nameContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'name',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      nameMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'name',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'name',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> nameIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'name',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'path',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      pathContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      pathMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'path',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'path',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> pathIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'path',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'revision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      revisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      revisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'revision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> revisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> sizeEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'size',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> sizeGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'size',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> sizeLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'size',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> sizeBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'size',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'tagIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'tagIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'tagIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'tagIds',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'tagIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'tagIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      tagIdsElementContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'tagIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      tagIdsElementMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'tagIds',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'tagIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsElementIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'tagIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'tagIds',
        length,
        true,
        length,
        true,
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'tagIds',
        0,
        true,
        0,
        true,
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'tagIds',
        0,
        false,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsLengthLessThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'tagIds',
        0,
        true,
        length,
        include,
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsLengthGreaterThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'tagIds',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> tagIdsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'tagIds',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeEqualTo(
    MediaType value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'type',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeGreaterThan(
    MediaType value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'type',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeLessThan(
    MediaType value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'type',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeBetween(
    MediaType lower,
    MediaType upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'type',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'type',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'type',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      typeContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'type',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
          QAfterFilterCondition>
      typeMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'type',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'type',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord,
      QAfterFilterCondition> typeIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'type',
        value: '',
      ));
    });
  }
}

extension CollectionAssetRecordQueryObject on QueryBuilder<
    CollectionAssetRecord, CollectionAssetRecord, QFilterCondition> {}

extension CollectionAssetRecordQueryLinks on QueryBuilder<CollectionAssetRecord,
    CollectionAssetRecord, QFilterCondition> {}

extension CollectionAssetRecordQuerySortBy
    on QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QSortBy> {
  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByAvailability() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByAvailabilityDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByBookmarkData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'bookmarkData', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByBookmarkDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'bookmarkData', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByDirectoryId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'directoryId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByDirectoryIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'directoryId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByLastModified() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastModified', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByLastModifiedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastModified', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByLastObservedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastObservedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByLastObservedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastObservedAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByName() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByNameDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByPathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortBySize() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'size', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortBySizeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'size', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByType() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'type', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      sortByTypeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'type', Sort.desc);
    });
  }
}

extension CollectionAssetRecordQuerySortThenBy
    on QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QSortThenBy> {
  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByAvailability() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByAvailabilityDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByBookmarkData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'bookmarkData', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByBookmarkDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'bookmarkData', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByDirectoryId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'directoryId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByDirectoryIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'directoryId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByLastModified() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastModified', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByLastModifiedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastModified', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByLastObservedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastObservedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByLastObservedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastObservedAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByName() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByNameDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'name', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByPathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenBySize() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'size', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenBySizeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'size', Sort.desc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByType() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'type', Sort.asc);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QAfterSortBy>
      thenByTypeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'type', Sort.desc);
    });
  }
}

extension CollectionAssetRecordQueryWhereDistinct
    on QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct> {
  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByAvailability({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'availability', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByBookmarkData({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'bookmarkData', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByDirectoryId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'directoryId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByLastModified() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'lastModified');
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByLastObservedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'lastObservedAt');
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByMediaId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'mediaId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByName({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'name', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByPath({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'path', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'revision', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctBySize() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'size');
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByTagIds() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'tagIds');
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetRecord, QDistinct>
      distinctByType({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'type', caseSensitive: caseSensitive);
    });
  }
}

extension CollectionAssetRecordQueryProperty on QueryBuilder<
    CollectionAssetRecord, CollectionAssetRecord, QQueryProperty> {
  QueryBuilder<CollectionAssetRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations>
      assetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assetId');
    });
  }

  QueryBuilder<CollectionAssetRecord, CollectionAssetAvailability,
      QQueryOperations> availabilityProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'availability');
    });
  }

  QueryBuilder<CollectionAssetRecord, String?, QQueryOperations>
      bookmarkDataProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'bookmarkData');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations>
      directoryIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'directoryId');
    });
  }

  QueryBuilder<CollectionAssetRecord, DateTime, QQueryOperations>
      lastModifiedProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'lastModified');
    });
  }

  QueryBuilder<CollectionAssetRecord, DateTime, QQueryOperations>
      lastObservedAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'lastObservedAt');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations>
      mediaIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'mediaId');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations> nameProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'name');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations> pathProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'path');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<CollectionAssetRecord, String, QQueryOperations>
      revisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'revision');
    });
  }

  QueryBuilder<CollectionAssetRecord, int, QQueryOperations> sizeProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'size');
    });
  }

  QueryBuilder<CollectionAssetRecord, List<String>, QQueryOperations>
      tagIdsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'tagIds');
    });
  }

  QueryBuilder<CollectionAssetRecord, MediaType, QQueryOperations>
      typeProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'type');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionContributionRecordCollection on Isar {
  IsarCollection<CollectionContributionRecord>
      get collectionContributionRecords => this.collection();
}

const CollectionContributionRecordSchema = CollectionSchema(
  name: r'CollectionContributionRecord',
  id: 8690224646754668558,
  properties: {
    r'assetId': PropertySchema(
      id: 0,
      name: r'assetId',
      type: IsarType.string,
    ),
    r'collectionId': PropertySchema(
      id: 1,
      name: r'collectionId',
      type: IsarType.string,
    ),
    r'contributionId': PropertySchema(
      id: 2,
      name: r'contributionId',
      type: IsarType.string,
    ),
    r'createdAt': PropertySchema(
      id: 3,
      name: r'createdAt',
      type: IsarType.dateTime,
    ),
    r'profileId': PropertySchema(
      id: 4,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'provenance': PropertySchema(
      id: 5,
      name: r'provenance',
      type: IsarType.string,
    ),
    r'revision': PropertySchema(
      id: 6,
      name: r'revision',
      type: IsarType.string,
    ),
    r'source': PropertySchema(
      id: 7,
      name: r'source',
      type: IsarType.string,
      enumMap: _CollectionContributionRecordsourceEnumValueMap,
    ),
    r'sourceId': PropertySchema(
      id: 8,
      name: r'sourceId',
      type: IsarType.string,
    )
  },
  estimateSize: _collectionContributionRecordEstimateSize,
  serialize: _collectionContributionRecordSerialize,
  deserialize: _collectionContributionRecordDeserialize,
  deserializeProp: _collectionContributionRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'contributionId': IndexSchema(
      id: 4779441538766036680,
      name: r'contributionId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'contributionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'collectionId': IndexSchema(
      id: -7489395134515229581,
      name: r'collectionId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'collectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'assetId': IndexSchema(
      id: 174362542210192109,
      name: r'assetId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionContributionRecordGetId,
  getLinks: _collectionContributionRecordGetLinks,
  attach: _collectionContributionRecordAttach,
  version: '3.1.0+1',
);

int _collectionContributionRecordEstimateSize(
  CollectionContributionRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.assetId.length * 3;
  bytesCount += 3 + object.collectionId.length * 3;
  bytesCount += 3 + object.contributionId.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  {
    final value = object.provenance;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.revision.length * 3;
  bytesCount += 3 + object.source.name.length * 3;
  bytesCount += 3 + object.sourceId.length * 3;
  return bytesCount;
}

void _collectionContributionRecordSerialize(
  CollectionContributionRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.assetId);
  writer.writeString(offsets[1], object.collectionId);
  writer.writeString(offsets[2], object.contributionId);
  writer.writeDateTime(offsets[3], object.createdAt);
  writer.writeString(offsets[4], object.profileId);
  writer.writeString(offsets[5], object.provenance);
  writer.writeString(offsets[6], object.revision);
  writer.writeString(offsets[7], object.source.name);
  writer.writeString(offsets[8], object.sourceId);
}

CollectionContributionRecord _collectionContributionRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionContributionRecord(
    assetId: reader.readString(offsets[0]),
    collectionId: reader.readString(offsets[1]),
    contributionId: reader.readString(offsets[2]),
    createdAt: reader.readDateTime(offsets[3]),
    profileId: reader.readString(offsets[4]),
    provenance: reader.readStringOrNull(offsets[5]),
    revision: reader.readString(offsets[6]),
    source: _CollectionContributionRecordsourceValueEnumMap[
            reader.readStringOrNull(offsets[7])] ??
        CollectionContributionSource.explicit,
    sourceId: reader.readString(offsets[8]),
  );
  object.id = id;
  return object;
}

P _collectionContributionRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (reader.readString(offset)) as P;
    case 2:
      return (reader.readString(offset)) as P;
    case 3:
      return (reader.readDateTime(offset)) as P;
    case 4:
      return (reader.readString(offset)) as P;
    case 5:
      return (reader.readStringOrNull(offset)) as P;
    case 6:
      return (reader.readString(offset)) as P;
    case 7:
      return (_CollectionContributionRecordsourceValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionContributionSource.explicit) as P;
    case 8:
      return (reader.readString(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionContributionRecordsourceEnumValueMap = {
  r'explicit': r'explicit',
  r'subject': r'subject',
  r'face': r'face',
};
const _CollectionContributionRecordsourceValueEnumMap = {
  r'explicit': CollectionContributionSource.explicit,
  r'subject': CollectionContributionSource.subject,
  r'face': CollectionContributionSource.face,
};

Id _collectionContributionRecordGetId(CollectionContributionRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionContributionRecordGetLinks(
    CollectionContributionRecord object) {
  return [];
}

void _collectionContributionRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionContributionRecord object) {
  object.id = id;
}

extension CollectionContributionRecordByIndex
    on IsarCollection<CollectionContributionRecord> {
  Future<CollectionContributionRecord?> getByContributionId(
      String contributionId) {
    return getByIndex(r'contributionId', [contributionId]);
  }

  CollectionContributionRecord? getByContributionIdSync(String contributionId) {
    return getByIndexSync(r'contributionId', [contributionId]);
  }

  Future<bool> deleteByContributionId(String contributionId) {
    return deleteByIndex(r'contributionId', [contributionId]);
  }

  bool deleteByContributionIdSync(String contributionId) {
    return deleteByIndexSync(r'contributionId', [contributionId]);
  }

  Future<List<CollectionContributionRecord?>> getAllByContributionId(
      List<String> contributionIdValues) {
    final values = contributionIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'contributionId', values);
  }

  List<CollectionContributionRecord?> getAllByContributionIdSync(
      List<String> contributionIdValues) {
    final values = contributionIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'contributionId', values);
  }

  Future<int> deleteAllByContributionId(List<String> contributionIdValues) {
    final values = contributionIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'contributionId', values);
  }

  int deleteAllByContributionIdSync(List<String> contributionIdValues) {
    final values = contributionIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'contributionId', values);
  }

  Future<Id> putByContributionId(CollectionContributionRecord object) {
    return putByIndex(r'contributionId', object);
  }

  Id putByContributionIdSync(CollectionContributionRecord object,
      {bool saveLinks = true}) {
    return putByIndexSync(r'contributionId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByContributionId(
      List<CollectionContributionRecord> objects) {
    return putAllByIndex(r'contributionId', objects);
  }

  List<Id> putAllByContributionIdSync(
      List<CollectionContributionRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'contributionId', objects, saveLinks: saveLinks);
  }
}

extension CollectionContributionRecordQueryWhereSort on QueryBuilder<
    CollectionContributionRecord, CollectionContributionRecord, QWhere> {
  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension CollectionContributionRecordQueryWhere on QueryBuilder<
    CollectionContributionRecord, CollectionContributionRecord, QWhereClause> {
  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> contributionIdEqualTo(String contributionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'contributionId',
        value: [contributionId],
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> contributionIdNotEqualTo(String contributionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'contributionId',
              lower: [],
              upper: [contributionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'contributionId',
              lower: [contributionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'contributionId',
              lower: [contributionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'contributionId',
              lower: [],
              upper: [contributionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> collectionIdEqualTo(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [collectionId],
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> collectionIdNotEqualTo(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> assetIdEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [assetId],
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterWhereClause> assetIdNotEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionContributionRecordQueryFilter on QueryBuilder<
    CollectionContributionRecord,
    CollectionContributionRecord,
    QFilterCondition> {
  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      assetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      assetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'assetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'collectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      collectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      collectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'collectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> collectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'contributionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'contributionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'contributionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'contributionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'contributionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'contributionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      contributionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'contributionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      contributionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'contributionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'contributionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> contributionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'contributionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> createdAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'createdAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'provenance',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'provenance',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'provenance',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'provenance',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'provenance',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'provenance',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'provenance',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'provenance',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      provenanceContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'provenance',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      provenanceMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'provenance',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'provenance',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> provenanceIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'provenance',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'revision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      revisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      revisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'revision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> revisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceEqualTo(
    CollectionContributionSource value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'source',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceGreaterThan(
    CollectionContributionSource value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'source',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceLessThan(
    CollectionContributionSource value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'source',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceBetween(
    CollectionContributionSource lower,
    CollectionContributionSource upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'source',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'source',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'source',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      sourceContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'source',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      sourceMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'source',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'source',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'source',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'sourceId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'sourceId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'sourceId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'sourceId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'sourceId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      sourceIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'sourceId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
          QAfterFilterCondition>
      sourceIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'sourceId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterFilterCondition> sourceIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'sourceId',
        value: '',
      ));
    });
  }
}

extension CollectionContributionRecordQueryObject on QueryBuilder<
    CollectionContributionRecord,
    CollectionContributionRecord,
    QFilterCondition> {}

extension CollectionContributionRecordQueryLinks on QueryBuilder<
    CollectionContributionRecord,
    CollectionContributionRecord,
    QFilterCondition> {}

extension CollectionContributionRecordQuerySortBy on QueryBuilder<
    CollectionContributionRecord, CollectionContributionRecord, QSortBy> {
  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByContributionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByContributionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByProvenance() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'provenance', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByProvenanceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'provenance', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortBySource() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'source', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortBySourceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'source', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortBySourceId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> sortBySourceIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceId', Sort.desc);
    });
  }
}

extension CollectionContributionRecordQuerySortThenBy on QueryBuilder<
    CollectionContributionRecord, CollectionContributionRecord, QSortThenBy> {
  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByContributionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByContributionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByProvenance() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'provenance', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByProvenanceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'provenance', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenBySource() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'source', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenBySourceDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'source', Sort.desc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenBySourceId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceId', Sort.asc);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QAfterSortBy> thenBySourceIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceId', Sort.desc);
    });
  }
}

extension CollectionContributionRecordQueryWhereDistinct on QueryBuilder<
    CollectionContributionRecord, CollectionContributionRecord, QDistinct> {
  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'collectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByContributionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'contributionId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'createdAt');
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByProvenance({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'provenance', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctByRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'revision', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctBySource({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'source', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionRecord,
      QDistinct> distinctBySourceId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sourceId', caseSensitive: caseSensitive);
    });
  }
}

extension CollectionContributionRecordQueryProperty on QueryBuilder<
    CollectionContributionRecord,
    CollectionContributionRecord,
    QQueryProperty> {
  QueryBuilder<CollectionContributionRecord, int, QQueryOperations>
      idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionContributionRecord, String, QQueryOperations>
      assetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assetId');
    });
  }

  QueryBuilder<CollectionContributionRecord, String, QQueryOperations>
      collectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'collectionId');
    });
  }

  QueryBuilder<CollectionContributionRecord, String, QQueryOperations>
      contributionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'contributionId');
    });
  }

  QueryBuilder<CollectionContributionRecord, DateTime, QQueryOperations>
      createdAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'createdAt');
    });
  }

  QueryBuilder<CollectionContributionRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<CollectionContributionRecord, String?, QQueryOperations>
      provenanceProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'provenance');
    });
  }

  QueryBuilder<CollectionContributionRecord, String, QQueryOperations>
      revisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'revision');
    });
  }

  QueryBuilder<CollectionContributionRecord, CollectionContributionSource,
      QQueryOperations> sourceProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'source');
    });
  }

  QueryBuilder<CollectionContributionRecord, String, QQueryOperations>
      sourceIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sourceId');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionMemberRecordCollection on Isar {
  IsarCollection<CollectionMemberRecord> get collectionMemberRecords =>
      this.collection();
}

const CollectionMemberRecordSchema = CollectionSchema(
  name: r'CollectionMemberRecord',
  id: 6176568151142315519,
  properties: {
    r'assetId': PropertySchema(
      id: 0,
      name: r'assetId',
      type: IsarType.string,
    ),
    r'availability': PropertySchema(
      id: 1,
      name: r'availability',
      type: IsarType.string,
      enumMap: _CollectionMemberRecordavailabilityEnumValueMap,
    ),
    r'collectionId': PropertySchema(
      id: 2,
      name: r'collectionId',
      type: IsarType.string,
    ),
    r'contributionCount': PropertySchema(
      id: 3,
      name: r'contributionCount',
      type: IsarType.long,
    ),
    r'memberId': PropertySchema(
      id: 4,
      name: r'memberId',
      type: IsarType.string,
    ),
    r'profileId': PropertySchema(
      id: 5,
      name: r'profileId',
      type: IsarType.string,
    )
  },
  estimateSize: _collectionMemberRecordEstimateSize,
  serialize: _collectionMemberRecordSerialize,
  deserialize: _collectionMemberRecordDeserialize,
  deserializeProp: _collectionMemberRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'memberId': IndexSchema(
      id: 5707689632932325803,
      name: r'memberId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'memberId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'collectionId_profileId_assetId': IndexSchema(
      id: 3505610593555933813,
      name: r'collectionId_profileId_assetId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'collectionId',
          type: IndexType.hash,
          caseSensitive: true,
        ),
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        ),
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'assetId': IndexSchema(
      id: 174362542210192109,
      name: r'assetId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.value,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionMemberRecordGetId,
  getLinks: _collectionMemberRecordGetLinks,
  attach: _collectionMemberRecordAttach,
  version: '3.1.0+1',
);

int _collectionMemberRecordEstimateSize(
  CollectionMemberRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.assetId.length * 3;
  bytesCount += 3 + object.availability.name.length * 3;
  bytesCount += 3 + object.collectionId.length * 3;
  bytesCount += 3 + object.memberId.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  return bytesCount;
}

void _collectionMemberRecordSerialize(
  CollectionMemberRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.assetId);
  writer.writeString(offsets[1], object.availability.name);
  writer.writeString(offsets[2], object.collectionId);
  writer.writeLong(offsets[3], object.contributionCount);
  writer.writeString(offsets[4], object.memberId);
  writer.writeString(offsets[5], object.profileId);
}

CollectionMemberRecord _collectionMemberRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionMemberRecord(
    assetId: reader.readString(offsets[0]),
    availability: _CollectionMemberRecordavailabilityValueEnumMap[
            reader.readStringOrNull(offsets[1])] ??
        CollectionAssetAvailability.available,
    collectionId: reader.readString(offsets[2]),
    contributionCount: reader.readLong(offsets[3]),
    memberId: reader.readString(offsets[4]),
    profileId: reader.readString(offsets[5]),
  );
  object.id = id;
  return object;
}

P _collectionMemberRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (_CollectionMemberRecordavailabilityValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionAssetAvailability.available) as P;
    case 2:
      return (reader.readString(offset)) as P;
    case 3:
      return (reader.readLong(offset)) as P;
    case 4:
      return (reader.readString(offset)) as P;
    case 5:
      return (reader.readString(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionMemberRecordavailabilityEnumValueMap = {
  r'available': r'available',
  r'missing': r'missing',
  r'accessDenied': r'accessDenied',
};
const _CollectionMemberRecordavailabilityValueEnumMap = {
  r'available': CollectionAssetAvailability.available,
  r'missing': CollectionAssetAvailability.missing,
  r'accessDenied': CollectionAssetAvailability.accessDenied,
};

Id _collectionMemberRecordGetId(CollectionMemberRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionMemberRecordGetLinks(
    CollectionMemberRecord object) {
  return [];
}

void _collectionMemberRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionMemberRecord object) {
  object.id = id;
}

extension CollectionMemberRecordByIndex
    on IsarCollection<CollectionMemberRecord> {
  Future<CollectionMemberRecord?> getByMemberId(String memberId) {
    return getByIndex(r'memberId', [memberId]);
  }

  CollectionMemberRecord? getByMemberIdSync(String memberId) {
    return getByIndexSync(r'memberId', [memberId]);
  }

  Future<bool> deleteByMemberId(String memberId) {
    return deleteByIndex(r'memberId', [memberId]);
  }

  bool deleteByMemberIdSync(String memberId) {
    return deleteByIndexSync(r'memberId', [memberId]);
  }

  Future<List<CollectionMemberRecord?>> getAllByMemberId(
      List<String> memberIdValues) {
    final values = memberIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'memberId', values);
  }

  List<CollectionMemberRecord?> getAllByMemberIdSync(
      List<String> memberIdValues) {
    final values = memberIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'memberId', values);
  }

  Future<int> deleteAllByMemberId(List<String> memberIdValues) {
    final values = memberIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'memberId', values);
  }

  int deleteAllByMemberIdSync(List<String> memberIdValues) {
    final values = memberIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'memberId', values);
  }

  Future<Id> putByMemberId(CollectionMemberRecord object) {
    return putByIndex(r'memberId', object);
  }

  Id putByMemberIdSync(CollectionMemberRecord object, {bool saveLinks = true}) {
    return putByIndexSync(r'memberId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByMemberId(List<CollectionMemberRecord> objects) {
    return putAllByIndex(r'memberId', objects);
  }

  List<Id> putAllByMemberIdSync(List<CollectionMemberRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'memberId', objects, saveLinks: saveLinks);
  }
}

extension CollectionMemberRecordQueryWhereSort
    on QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QWhere> {
  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterWhere>
      anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterWhere>
      anyAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        const IndexWhereClause.any(indexName: r'assetId'),
      );
    });
  }
}

extension CollectionMemberRecordQueryWhere on QueryBuilder<
    CollectionMemberRecord, CollectionMemberRecord, QWhereClause> {
  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> memberIdEqualTo(String memberId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'memberId',
        value: [memberId],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> memberIdNotEqualTo(String memberId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'memberId',
              lower: [],
              upper: [memberId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'memberId',
              lower: [memberId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'memberId',
              lower: [memberId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'memberId',
              lower: [],
              upper: [memberId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterWhereClause>
      collectionIdEqualToAnyProfileIdAssetId(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId_profileId_assetId',
        value: [collectionId],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterWhereClause>
      collectionIdNotEqualToAnyProfileIdAssetId(String collectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterWhereClause>
      collectionIdProfileIdEqualToAnyAssetId(
          String collectionId, String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId_profileId_assetId',
        value: [collectionId, profileId],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterWhereClause>
      collectionIdEqualToProfileIdNotEqualToAnyAssetId(
          String collectionId, String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId],
              upper: [collectionId, profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId, profileId],
              includeLower: false,
              upper: [collectionId],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId, profileId],
              includeLower: false,
              upper: [collectionId],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId],
              upper: [collectionId, profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterWhereClause>
      collectionIdProfileIdAssetIdEqualTo(
          String collectionId, String profileId, String assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId_profileId_assetId',
        value: [collectionId, profileId, assetId],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterWhereClause>
      collectionIdProfileIdEqualToAssetIdNotEqualTo(
          String collectionId, String profileId, String assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId, profileId],
              upper: [collectionId, profileId, assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId, profileId, assetId],
              includeLower: false,
              upper: [collectionId, profileId],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId, profileId, assetId],
              includeLower: false,
              upper: [collectionId, profileId],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId_profileId_assetId',
              lower: [collectionId, profileId],
              upper: [collectionId, profileId, assetId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [assetId],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdNotEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdGreaterThan(
    String assetId, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'assetId',
        lower: [assetId],
        includeLower: include,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdLessThan(
    String assetId, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'assetId',
        lower: [],
        upper: [assetId],
        includeUpper: include,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdBetween(
    String lowerAssetId,
    String upperAssetId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'assetId',
        lower: [lowerAssetId],
        includeLower: includeLower,
        upper: [upperAssetId],
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdStartsWith(String AssetIdPrefix) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'assetId',
        lower: [AssetIdPrefix],
        upper: ['$AssetIdPrefix\u{FFFFF}'],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [''],
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterWhereClause> assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.lessThan(
              indexName: r'assetId',
              upper: [''],
            ))
            .addWhereClause(IndexWhereClause.greaterThan(
              indexName: r'assetId',
              lower: [''],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.greaterThan(
              indexName: r'assetId',
              lower: [''],
            ))
            .addWhereClause(IndexWhereClause.lessThan(
              indexName: r'assetId',
              upper: [''],
            ));
      }
    });
  }
}

extension CollectionMemberRecordQueryFilter on QueryBuilder<
    CollectionMemberRecord, CollectionMemberRecord, QFilterCondition> {
  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      assetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      assetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'assetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityEqualTo(
    CollectionAssetAvailability value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityGreaterThan(
    CollectionAssetAvailability value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityLessThan(
    CollectionAssetAvailability value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityBetween(
    CollectionAssetAvailability lower,
    CollectionAssetAvailability upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'availability',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      availabilityContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'availability',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      availabilityMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'availability',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'availability',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> availabilityIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'availability',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'collectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      collectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      collectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'collectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> collectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> contributionCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'contributionCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> contributionCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'contributionCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> contributionCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'contributionCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> contributionCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'contributionCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'memberId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'memberId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'memberId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'memberId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'memberId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'memberId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      memberIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'memberId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      memberIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'memberId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'memberId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> memberIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'memberId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }
}

extension CollectionMemberRecordQueryObject on QueryBuilder<
    CollectionMemberRecord, CollectionMemberRecord, QFilterCondition> {}

extension CollectionMemberRecordQueryLinks on QueryBuilder<
    CollectionMemberRecord, CollectionMemberRecord, QFilterCondition> {}

extension CollectionMemberRecordQuerySortBy
    on QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QSortBy> {
  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByAvailability() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByAvailabilityDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByContributionCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByContributionCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByMemberId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'memberId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByMemberIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'memberId', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }
}

extension CollectionMemberRecordQuerySortThenBy on QueryBuilder<
    CollectionMemberRecord, CollectionMemberRecord, QSortThenBy> {
  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByAvailability() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByAvailabilityDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'availability', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByContributionCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByContributionCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'contributionCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByMemberId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'memberId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByMemberIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'memberId', Sort.desc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QAfterSortBy>
      thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }
}

extension CollectionMemberRecordQueryWhereDistinct
    on QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct> {
  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct>
      distinctByAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct>
      distinctByAvailability({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'availability', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct>
      distinctByCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'collectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct>
      distinctByContributionCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'contributionCount');
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct>
      distinctByMemberId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'memberId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionMemberRecord, QDistinct>
      distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }
}

extension CollectionMemberRecordQueryProperty on QueryBuilder<
    CollectionMemberRecord, CollectionMemberRecord, QQueryProperty> {
  QueryBuilder<CollectionMemberRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionMemberRecord, String, QQueryOperations>
      assetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assetId');
    });
  }

  QueryBuilder<CollectionMemberRecord, CollectionAssetAvailability,
      QQueryOperations> availabilityProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'availability');
    });
  }

  QueryBuilder<CollectionMemberRecord, String, QQueryOperations>
      collectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'collectionId');
    });
  }

  QueryBuilder<CollectionMemberRecord, int, QQueryOperations>
      contributionCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'contributionCount');
    });
  }

  QueryBuilder<CollectionMemberRecord, String, QQueryOperations>
      memberIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'memberId');
    });
  }

  QueryBuilder<CollectionMemberRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetFaceAnchorRecordCollection on Isar {
  IsarCollection<FaceAnchorRecord> get faceAnchorRecords => this.collection();
}

const FaceAnchorRecordSchema = CollectionSchema(
  name: r'FaceAnchorRecord',
  id: 7414087122861825081,
  properties: {
    r'anchorId': PropertySchema(
      id: 0,
      name: r'anchorId',
      type: IsarType.string,
    ),
    r'assetId': PropertySchema(
      id: 1,
      name: r'assetId',
      type: IsarType.string,
    ),
    r'createdAt': PropertySchema(
      id: 2,
      name: r'createdAt',
      type: IsarType.dateTime,
    ),
    r'height': PropertySchema(
      id: 3,
      name: r'height',
      type: IsarType.double,
    ),
    r'left': PropertySchema(
      id: 4,
      name: r'left',
      type: IsarType.double,
    ),
    r'mediaId': PropertySchema(
      id: 5,
      name: r'mediaId',
      type: IsarType.string,
    ),
    r'modelVersion': PropertySchema(
      id: 6,
      name: r'modelVersion',
      type: IsarType.string,
    ),
    r'path': PropertySchema(
      id: 7,
      name: r'path',
      type: IsarType.string,
    ),
    r'profileId': PropertySchema(
      id: 8,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'revision': PropertySchema(
      id: 9,
      name: r'revision',
      type: IsarType.string,
    ),
    r'top': PropertySchema(
      id: 10,
      name: r'top',
      type: IsarType.double,
    ),
    r'width': PropertySchema(
      id: 11,
      name: r'width',
      type: IsarType.double,
    )
  },
  estimateSize: _faceAnchorRecordEstimateSize,
  serialize: _faceAnchorRecordSerialize,
  deserialize: _faceAnchorRecordDeserialize,
  deserializeProp: _faceAnchorRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'anchorId': IndexSchema(
      id: -52662235561063226,
      name: r'anchorId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'anchorId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'assetId': IndexSchema(
      id: 174362542210192109,
      name: r'assetId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'mediaId': IndexSchema(
      id: -8001372983137409759,
      name: r'mediaId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'mediaId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _faceAnchorRecordGetId,
  getLinks: _faceAnchorRecordGetLinks,
  attach: _faceAnchorRecordAttach,
  version: '3.1.0+1',
);

int _faceAnchorRecordEstimateSize(
  FaceAnchorRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.anchorId.length * 3;
  bytesCount += 3 + object.assetId.length * 3;
  bytesCount += 3 + object.mediaId.length * 3;
  bytesCount += 3 + object.modelVersion.length * 3;
  bytesCount += 3 + object.path.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  bytesCount += 3 + object.revision.length * 3;
  return bytesCount;
}

void _faceAnchorRecordSerialize(
  FaceAnchorRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.anchorId);
  writer.writeString(offsets[1], object.assetId);
  writer.writeDateTime(offsets[2], object.createdAt);
  writer.writeDouble(offsets[3], object.height);
  writer.writeDouble(offsets[4], object.left);
  writer.writeString(offsets[5], object.mediaId);
  writer.writeString(offsets[6], object.modelVersion);
  writer.writeString(offsets[7], object.path);
  writer.writeString(offsets[8], object.profileId);
  writer.writeString(offsets[9], object.revision);
  writer.writeDouble(offsets[10], object.top);
  writer.writeDouble(offsets[11], object.width);
}

FaceAnchorRecord _faceAnchorRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = FaceAnchorRecord(
    anchorId: reader.readString(offsets[0]),
    assetId: reader.readString(offsets[1]),
    createdAt: reader.readDateTime(offsets[2]),
    height: reader.readDouble(offsets[3]),
    left: reader.readDouble(offsets[4]),
    mediaId: reader.readString(offsets[5]),
    modelVersion: reader.readString(offsets[6]),
    path: reader.readString(offsets[7]),
    profileId: reader.readString(offsets[8]),
    revision: reader.readString(offsets[9]),
    top: reader.readDouble(offsets[10]),
    width: reader.readDouble(offsets[11]),
  );
  object.id = id;
  return object;
}

P _faceAnchorRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (reader.readString(offset)) as P;
    case 2:
      return (reader.readDateTime(offset)) as P;
    case 3:
      return (reader.readDouble(offset)) as P;
    case 4:
      return (reader.readDouble(offset)) as P;
    case 5:
      return (reader.readString(offset)) as P;
    case 6:
      return (reader.readString(offset)) as P;
    case 7:
      return (reader.readString(offset)) as P;
    case 8:
      return (reader.readString(offset)) as P;
    case 9:
      return (reader.readString(offset)) as P;
    case 10:
      return (reader.readDouble(offset)) as P;
    case 11:
      return (reader.readDouble(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

Id _faceAnchorRecordGetId(FaceAnchorRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _faceAnchorRecordGetLinks(FaceAnchorRecord object) {
  return [];
}

void _faceAnchorRecordAttach(
    IsarCollection<dynamic> col, Id id, FaceAnchorRecord object) {
  object.id = id;
}

extension FaceAnchorRecordByIndex on IsarCollection<FaceAnchorRecord> {
  Future<FaceAnchorRecord?> getByAnchorId(String anchorId) {
    return getByIndex(r'anchorId', [anchorId]);
  }

  FaceAnchorRecord? getByAnchorIdSync(String anchorId) {
    return getByIndexSync(r'anchorId', [anchorId]);
  }

  Future<bool> deleteByAnchorId(String anchorId) {
    return deleteByIndex(r'anchorId', [anchorId]);
  }

  bool deleteByAnchorIdSync(String anchorId) {
    return deleteByIndexSync(r'anchorId', [anchorId]);
  }

  Future<List<FaceAnchorRecord?>> getAllByAnchorId(
      List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'anchorId', values);
  }

  List<FaceAnchorRecord?> getAllByAnchorIdSync(List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'anchorId', values);
  }

  Future<int> deleteAllByAnchorId(List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'anchorId', values);
  }

  int deleteAllByAnchorIdSync(List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'anchorId', values);
  }

  Future<Id> putByAnchorId(FaceAnchorRecord object) {
    return putByIndex(r'anchorId', object);
  }

  Id putByAnchorIdSync(FaceAnchorRecord object, {bool saveLinks = true}) {
    return putByIndexSync(r'anchorId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByAnchorId(List<FaceAnchorRecord> objects) {
    return putAllByIndex(r'anchorId', objects);
  }

  List<Id> putAllByAnchorIdSync(List<FaceAnchorRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'anchorId', objects, saveLinks: saveLinks);
  }
}

extension FaceAnchorRecordQueryWhereSort
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QWhere> {
  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension FaceAnchorRecordQueryWhere
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QWhereClause> {
  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause> idEqualTo(
      Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      anchorIdEqualTo(String anchorId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'anchorId',
        value: [anchorId],
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      anchorIdNotEqualTo(String anchorId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [],
              upper: [anchorId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [anchorId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [anchorId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [],
              upper: [anchorId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      assetIdEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [assetId],
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      assetIdNotEqualTo(String assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      mediaIdEqualTo(String mediaId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'mediaId',
        value: [mediaId],
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterWhereClause>
      mediaIdNotEqualTo(String mediaId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [],
              upper: [mediaId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [mediaId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [mediaId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'mediaId',
              lower: [],
              upper: [mediaId],
              includeUpper: false,
            ));
      }
    });
  }
}

extension FaceAnchorRecordQueryFilter
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QFilterCondition> {
  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'anchorId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'anchorId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'anchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      anchorIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'anchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'assetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      createdAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'createdAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      heightEqualTo(
    double value, {
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'height',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      heightGreaterThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'height',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      heightLessThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'height',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      heightBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'height',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      leftEqualTo(
    double value, {
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'left',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      leftGreaterThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'left',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      leftLessThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'left',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      leftBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'left',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'mediaId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'mediaId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'mediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      mediaIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'mediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'modelVersion',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'modelVersion',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'modelVersion',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'modelVersion',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'modelVersion',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'modelVersion',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'modelVersion',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'modelVersion',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'modelVersion',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      modelVersionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'modelVersion',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'path',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'path',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'path',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'path',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      pathIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'path',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'revision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'revision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      revisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      topEqualTo(
    double value, {
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'top',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      topGreaterThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'top',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      topLessThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'top',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      topBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'top',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      widthEqualTo(
    double value, {
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'width',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      widthGreaterThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'width',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      widthLessThan(
    double value, {
    bool include = false,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'width',
        value: value,
        epsilon: epsilon,
      ));
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterFilterCondition>
      widthBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
    double epsilon = Query.epsilon,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'width',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        epsilon: epsilon,
      ));
    });
  }
}

extension FaceAnchorRecordQueryObject
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QFilterCondition> {}

extension FaceAnchorRecordQueryLinks
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QFilterCondition> {}

extension FaceAnchorRecordQuerySortBy
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QSortBy> {
  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByHeight() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'height', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByHeightDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'height', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> sortByLeft() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'left', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByLeftDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'left', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByModelVersion() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'modelVersion', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByModelVersionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'modelVersion', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> sortByPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByPathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> sortByTop() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'top', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByTopDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'top', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> sortByWidth() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'width', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      sortByWidthDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'width', Sort.desc);
    });
  }
}

extension FaceAnchorRecordQuerySortThenBy
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QSortThenBy> {
  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByHeight() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'height', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByHeightDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'height', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> thenByLeft() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'left', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByLeftDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'left', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByModelVersion() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'modelVersion', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByModelVersionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'modelVersion', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> thenByPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByPathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'path', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> thenByTop() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'top', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByTopDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'top', Sort.desc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy> thenByWidth() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'width', Sort.asc);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QAfterSortBy>
      thenByWidthDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'width', Sort.desc);
    });
  }
}

extension FaceAnchorRecordQueryWhereDistinct
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct> {
  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByAnchorId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'anchorId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct> distinctByAssetId(
      {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'createdAt');
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByHeight() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'height');
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct> distinctByLeft() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'left');
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct> distinctByMediaId(
      {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'mediaId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByModelVersion({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'modelVersion', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct> distinctByPath(
      {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'path', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'revision', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct> distinctByTop() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'top');
    });
  }

  QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QDistinct>
      distinctByWidth() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'width');
    });
  }
}

extension FaceAnchorRecordQueryProperty
    on QueryBuilder<FaceAnchorRecord, FaceAnchorRecord, QQueryProperty> {
  QueryBuilder<FaceAnchorRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations> anchorIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'anchorId');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations> assetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assetId');
    });
  }

  QueryBuilder<FaceAnchorRecord, DateTime, QQueryOperations>
      createdAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'createdAt');
    });
  }

  QueryBuilder<FaceAnchorRecord, double, QQueryOperations> heightProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'height');
    });
  }

  QueryBuilder<FaceAnchorRecord, double, QQueryOperations> leftProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'left');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations> mediaIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'mediaId');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations>
      modelVersionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'modelVersion');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations> pathProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'path');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations> profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<FaceAnchorRecord, String, QQueryOperations> revisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'revision');
    });
  }

  QueryBuilder<FaceAnchorRecord, double, QQueryOperations> topProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'top');
    });
  }

  QueryBuilder<FaceAnchorRecord, double, QQueryOperations> widthProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'width');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetFaceAssignmentRecordCollection on Isar {
  IsarCollection<FaceAssignmentRecord> get faceAssignmentRecords =>
      this.collection();
}

const FaceAssignmentRecordSchema = CollectionSchema(
  name: r'FaceAssignmentRecord',
  id: -13211174261582191,
  properties: {
    r'anchorId': PropertySchema(
      id: 0,
      name: r'anchorId',
      type: IsarType.string,
    ),
    r'assignedAt': PropertySchema(
      id: 1,
      name: r'assignedAt',
      type: IsarType.dateTime,
    ),
    r'personCollectionId': PropertySchema(
      id: 2,
      name: r'personCollectionId',
      type: IsarType.string,
    ),
    r'profileId': PropertySchema(
      id: 3,
      name: r'profileId',
      type: IsarType.string,
    )
  },
  estimateSize: _faceAssignmentRecordEstimateSize,
  serialize: _faceAssignmentRecordSerialize,
  deserialize: _faceAssignmentRecordDeserialize,
  deserializeProp: _faceAssignmentRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'anchorId': IndexSchema(
      id: -52662235561063226,
      name: r'anchorId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'anchorId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'personCollectionId': IndexSchema(
      id: 5422254017990006341,
      name: r'personCollectionId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'personCollectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _faceAssignmentRecordGetId,
  getLinks: _faceAssignmentRecordGetLinks,
  attach: _faceAssignmentRecordAttach,
  version: '3.1.0+1',
);

int _faceAssignmentRecordEstimateSize(
  FaceAssignmentRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.anchorId.length * 3;
  bytesCount += 3 + object.personCollectionId.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  return bytesCount;
}

void _faceAssignmentRecordSerialize(
  FaceAssignmentRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.anchorId);
  writer.writeDateTime(offsets[1], object.assignedAt);
  writer.writeString(offsets[2], object.personCollectionId);
  writer.writeString(offsets[3], object.profileId);
}

FaceAssignmentRecord _faceAssignmentRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = FaceAssignmentRecord(
    anchorId: reader.readString(offsets[0]),
    assignedAt: reader.readDateTime(offsets[1]),
    personCollectionId: reader.readString(offsets[2]),
    profileId: reader.readString(offsets[3]),
  );
  object.id = id;
  return object;
}

P _faceAssignmentRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (reader.readDateTime(offset)) as P;
    case 2:
      return (reader.readString(offset)) as P;
    case 3:
      return (reader.readString(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

Id _faceAssignmentRecordGetId(FaceAssignmentRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _faceAssignmentRecordGetLinks(
    FaceAssignmentRecord object) {
  return [];
}

void _faceAssignmentRecordAttach(
    IsarCollection<dynamic> col, Id id, FaceAssignmentRecord object) {
  object.id = id;
}

extension FaceAssignmentRecordByIndex on IsarCollection<FaceAssignmentRecord> {
  Future<FaceAssignmentRecord?> getByAnchorId(String anchorId) {
    return getByIndex(r'anchorId', [anchorId]);
  }

  FaceAssignmentRecord? getByAnchorIdSync(String anchorId) {
    return getByIndexSync(r'anchorId', [anchorId]);
  }

  Future<bool> deleteByAnchorId(String anchorId) {
    return deleteByIndex(r'anchorId', [anchorId]);
  }

  bool deleteByAnchorIdSync(String anchorId) {
    return deleteByIndexSync(r'anchorId', [anchorId]);
  }

  Future<List<FaceAssignmentRecord?>> getAllByAnchorId(
      List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'anchorId', values);
  }

  List<FaceAssignmentRecord?> getAllByAnchorIdSync(
      List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'anchorId', values);
  }

  Future<int> deleteAllByAnchorId(List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'anchorId', values);
  }

  int deleteAllByAnchorIdSync(List<String> anchorIdValues) {
    final values = anchorIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'anchorId', values);
  }

  Future<Id> putByAnchorId(FaceAssignmentRecord object) {
    return putByIndex(r'anchorId', object);
  }

  Id putByAnchorIdSync(FaceAssignmentRecord object, {bool saveLinks = true}) {
    return putByIndexSync(r'anchorId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByAnchorId(List<FaceAssignmentRecord> objects) {
    return putAllByIndex(r'anchorId', objects);
  }

  List<Id> putAllByAnchorIdSync(List<FaceAssignmentRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'anchorId', objects, saveLinks: saveLinks);
  }
}

extension FaceAssignmentRecordQueryWhereSort
    on QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QWhere> {
  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhere>
      anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension FaceAssignmentRecordQueryWhere
    on QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QWhereClause> {
  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      anchorIdEqualTo(String anchorId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'anchorId',
        value: [anchorId],
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      anchorIdNotEqualTo(String anchorId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [],
              upper: [anchorId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [anchorId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [anchorId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [],
              upper: [anchorId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      personCollectionIdEqualTo(String personCollectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'personCollectionId',
        value: [personCollectionId],
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterWhereClause>
      personCollectionIdNotEqualTo(String personCollectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'personCollectionId',
              lower: [],
              upper: [personCollectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'personCollectionId',
              lower: [personCollectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'personCollectionId',
              lower: [personCollectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'personCollectionId',
              lower: [],
              upper: [personCollectionId],
              includeUpper: false,
            ));
      }
    });
  }
}

extension FaceAssignmentRecordQueryFilter on QueryBuilder<FaceAssignmentRecord,
    FaceAssignmentRecord, QFilterCondition> {
  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'anchorId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
          QAfterFilterCondition>
      anchorIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
          QAfterFilterCondition>
      anchorIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'anchorId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'anchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> anchorIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'anchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> assignedAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assignedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> assignedAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assignedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> assignedAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assignedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> assignedAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assignedAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'personCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'personCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'personCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'personCollectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'personCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'personCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
          QAfterFilterCondition>
      personCollectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'personCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
          QAfterFilterCondition>
      personCollectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'personCollectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'personCollectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> personCollectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'personCollectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }
}

extension FaceAssignmentRecordQueryObject on QueryBuilder<FaceAssignmentRecord,
    FaceAssignmentRecord, QFilterCondition> {}

extension FaceAssignmentRecordQueryLinks on QueryBuilder<FaceAssignmentRecord,
    FaceAssignmentRecord, QFilterCondition> {}

extension FaceAssignmentRecordQuerySortBy
    on QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QSortBy> {
  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByAssignedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assignedAt', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByAssignedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assignedAt', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByPersonCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'personCollectionId', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByPersonCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'personCollectionId', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }
}

extension FaceAssignmentRecordQuerySortThenBy
    on QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QSortThenBy> {
  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByAssignedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assignedAt', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByAssignedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assignedAt', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByPersonCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'personCollectionId', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByPersonCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'personCollectionId', Sort.desc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QAfterSortBy>
      thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }
}

extension FaceAssignmentRecordQueryWhereDistinct
    on QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QDistinct> {
  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QDistinct>
      distinctByAnchorId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'anchorId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QDistinct>
      distinctByAssignedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assignedAt');
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QDistinct>
      distinctByPersonCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'personCollectionId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<FaceAssignmentRecord, FaceAssignmentRecord, QDistinct>
      distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }
}

extension FaceAssignmentRecordQueryProperty on QueryBuilder<
    FaceAssignmentRecord, FaceAssignmentRecord, QQueryProperty> {
  QueryBuilder<FaceAssignmentRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<FaceAssignmentRecord, String, QQueryOperations>
      anchorIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'anchorId');
    });
  }

  QueryBuilder<FaceAssignmentRecord, DateTime, QQueryOperations>
      assignedAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assignedAt');
    });
  }

  QueryBuilder<FaceAssignmentRecord, String, QQueryOperations>
      personCollectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'personCollectionId');
    });
  }

  QueryBuilder<FaceAssignmentRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionDecisionRecordCollection on Isar {
  IsarCollection<CollectionDecisionRecord> get collectionDecisionRecords =>
      this.collection();
}

const CollectionDecisionRecordSchema = CollectionSchema(
  name: r'CollectionDecisionRecord',
  id: -3177311629279870137,
  properties: {
    r'anchorId': PropertySchema(
      id: 0,
      name: r'anchorId',
      type: IsarType.string,
    ),
    r'assetId': PropertySchema(
      id: 1,
      name: r'assetId',
      type: IsarType.string,
    ),
    r'collectionId': PropertySchema(
      id: 2,
      name: r'collectionId',
      type: IsarType.string,
    ),
    r'createdAt': PropertySchema(
      id: 3,
      name: r'createdAt',
      type: IsarType.dateTime,
    ),
    r'decisionId': PropertySchema(
      id: 4,
      name: r'decisionId',
      type: IsarType.string,
    ),
    r'kind': PropertySchema(
      id: 5,
      name: r'kind',
      type: IsarType.string,
      enumMap: _CollectionDecisionRecordkindEnumValueMap,
    ),
    r'profileId': PropertySchema(
      id: 6,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'reason': PropertySchema(
      id: 7,
      name: r'reason',
      type: IsarType.string,
    ),
    r'relatedCollectionId': PropertySchema(
      id: 8,
      name: r'relatedCollectionId',
      type: IsarType.string,
    ),
    r'revision': PropertySchema(
      id: 9,
      name: r'revision',
      type: IsarType.string,
    )
  },
  estimateSize: _collectionDecisionRecordEstimateSize,
  serialize: _collectionDecisionRecordSerialize,
  deserialize: _collectionDecisionRecordDeserialize,
  deserializeProp: _collectionDecisionRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'decisionId': IndexSchema(
      id: 5949350061253174314,
      name: r'decisionId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'decisionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'collectionId': IndexSchema(
      id: -7489395134515229581,
      name: r'collectionId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'collectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'relatedCollectionId': IndexSchema(
      id: 9047282764852410926,
      name: r'relatedCollectionId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'relatedCollectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'assetId': IndexSchema(
      id: 174362542210192109,
      name: r'assetId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'anchorId': IndexSchema(
      id: -52662235561063226,
      name: r'anchorId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'anchorId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionDecisionRecordGetId,
  getLinks: _collectionDecisionRecordGetLinks,
  attach: _collectionDecisionRecordAttach,
  version: '3.1.0+1',
);

int _collectionDecisionRecordEstimateSize(
  CollectionDecisionRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  {
    final value = object.anchorId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.assetId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.collectionId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.decisionId.length * 3;
  bytesCount += 3 + object.kind.name.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  {
    final value = object.reason;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.relatedCollectionId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.revision;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  return bytesCount;
}

void _collectionDecisionRecordSerialize(
  CollectionDecisionRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.anchorId);
  writer.writeString(offsets[1], object.assetId);
  writer.writeString(offsets[2], object.collectionId);
  writer.writeDateTime(offsets[3], object.createdAt);
  writer.writeString(offsets[4], object.decisionId);
  writer.writeString(offsets[5], object.kind.name);
  writer.writeString(offsets[6], object.profileId);
  writer.writeString(offsets[7], object.reason);
  writer.writeString(offsets[8], object.relatedCollectionId);
  writer.writeString(offsets[9], object.revision);
}

CollectionDecisionRecord _collectionDecisionRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionDecisionRecord(
    anchorId: reader.readStringOrNull(offsets[0]),
    assetId: reader.readStringOrNull(offsets[1]),
    collectionId: reader.readStringOrNull(offsets[2]),
    createdAt: reader.readDateTime(offsets[3]),
    decisionId: reader.readString(offsets[4]),
    kind: _CollectionDecisionRecordkindValueEnumMap[
            reader.readStringOrNull(offsets[5])] ??
        CollectionDecisionKind.personConfirmed,
    profileId: reader.readString(offsets[6]),
    reason: reader.readStringOrNull(offsets[7]),
    relatedCollectionId: reader.readStringOrNull(offsets[8]),
    revision: reader.readStringOrNull(offsets[9]),
  );
  object.id = id;
  return object;
}

P _collectionDecisionRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readStringOrNull(offset)) as P;
    case 1:
      return (reader.readStringOrNull(offset)) as P;
    case 2:
      return (reader.readStringOrNull(offset)) as P;
    case 3:
      return (reader.readDateTime(offset)) as P;
    case 4:
      return (reader.readString(offset)) as P;
    case 5:
      return (_CollectionDecisionRecordkindValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionDecisionKind.personConfirmed) as P;
    case 6:
      return (reader.readString(offset)) as P;
    case 7:
      return (reader.readStringOrNull(offset)) as P;
    case 8:
      return (reader.readStringOrNull(offset)) as P;
    case 9:
      return (reader.readStringOrNull(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionDecisionRecordkindEnumValueMap = {
  r'personConfirmed': r'personConfirmed',
  r'faceRejected': r'faceRejected',
  r'photoRemoved': r'photoRemoved',
  r'differentPeople': r'differentPeople',
  r'subjectDismissed': r'subjectDismissed',
};
const _CollectionDecisionRecordkindValueEnumMap = {
  r'personConfirmed': CollectionDecisionKind.personConfirmed,
  r'faceRejected': CollectionDecisionKind.faceRejected,
  r'photoRemoved': CollectionDecisionKind.photoRemoved,
  r'differentPeople': CollectionDecisionKind.differentPeople,
  r'subjectDismissed': CollectionDecisionKind.subjectDismissed,
};

Id _collectionDecisionRecordGetId(CollectionDecisionRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionDecisionRecordGetLinks(
    CollectionDecisionRecord object) {
  return [];
}

void _collectionDecisionRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionDecisionRecord object) {
  object.id = id;
}

extension CollectionDecisionRecordByIndex
    on IsarCollection<CollectionDecisionRecord> {
  Future<CollectionDecisionRecord?> getByDecisionId(String decisionId) {
    return getByIndex(r'decisionId', [decisionId]);
  }

  CollectionDecisionRecord? getByDecisionIdSync(String decisionId) {
    return getByIndexSync(r'decisionId', [decisionId]);
  }

  Future<bool> deleteByDecisionId(String decisionId) {
    return deleteByIndex(r'decisionId', [decisionId]);
  }

  bool deleteByDecisionIdSync(String decisionId) {
    return deleteByIndexSync(r'decisionId', [decisionId]);
  }

  Future<List<CollectionDecisionRecord?>> getAllByDecisionId(
      List<String> decisionIdValues) {
    final values = decisionIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'decisionId', values);
  }

  List<CollectionDecisionRecord?> getAllByDecisionIdSync(
      List<String> decisionIdValues) {
    final values = decisionIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'decisionId', values);
  }

  Future<int> deleteAllByDecisionId(List<String> decisionIdValues) {
    final values = decisionIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'decisionId', values);
  }

  int deleteAllByDecisionIdSync(List<String> decisionIdValues) {
    final values = decisionIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'decisionId', values);
  }

  Future<Id> putByDecisionId(CollectionDecisionRecord object) {
    return putByIndex(r'decisionId', object);
  }

  Id putByDecisionIdSync(CollectionDecisionRecord object,
      {bool saveLinks = true}) {
    return putByIndexSync(r'decisionId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByDecisionId(List<CollectionDecisionRecord> objects) {
    return putAllByIndex(r'decisionId', objects);
  }

  List<Id> putAllByDecisionIdSync(List<CollectionDecisionRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'decisionId', objects, saveLinks: saveLinks);
  }
}

extension CollectionDecisionRecordQueryWhereSort on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QWhere> {
  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterWhere>
      anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension CollectionDecisionRecordQueryWhere on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QWhereClause> {
  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> decisionIdEqualTo(String decisionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'decisionId',
        value: [decisionId],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> decisionIdNotEqualTo(String decisionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'decisionId',
              lower: [],
              upper: [decisionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'decisionId',
              lower: [decisionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'decisionId',
              lower: [decisionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'decisionId',
              lower: [],
              upper: [decisionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> collectionIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [null],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> collectionIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'collectionId',
        lower: [null],
        includeLower: false,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> collectionIdEqualTo(String? collectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [collectionId],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> collectionIdNotEqualTo(String? collectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> relatedCollectionIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'relatedCollectionId',
        value: [null],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> relatedCollectionIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'relatedCollectionId',
        lower: [null],
        includeLower: false,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterWhereClause>
      relatedCollectionIdEqualTo(String? relatedCollectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'relatedCollectionId',
        value: [relatedCollectionId],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterWhereClause>
      relatedCollectionIdNotEqualTo(String? relatedCollectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'relatedCollectionId',
              lower: [],
              upper: [relatedCollectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'relatedCollectionId',
              lower: [relatedCollectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'relatedCollectionId',
              lower: [relatedCollectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'relatedCollectionId',
              lower: [],
              upper: [relatedCollectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> assetIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [null],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> assetIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'assetId',
        lower: [null],
        includeLower: false,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> assetIdEqualTo(String? assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [assetId],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> assetIdNotEqualTo(String? assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> anchorIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'anchorId',
        value: [null],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> anchorIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'anchorId',
        lower: [null],
        includeLower: false,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> anchorIdEqualTo(String? anchorId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'anchorId',
        value: [anchorId],
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterWhereClause> anchorIdNotEqualTo(String? anchorId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [],
              upper: [anchorId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [anchorId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [anchorId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'anchorId',
              lower: [],
              upper: [anchorId],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionDecisionRecordQueryFilter on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QFilterCondition> {
  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'anchorId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'anchorId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'anchorId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      anchorIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'anchorId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      anchorIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'anchorId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'anchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> anchorIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'anchorId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'assetId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'assetId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      assetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      assetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'assetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'collectionId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'collectionId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'collectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      collectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      collectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'collectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> collectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> createdAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'createdAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'decisionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'decisionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'decisionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'decisionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'decisionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'decisionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      decisionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'decisionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      decisionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'decisionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'decisionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> decisionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'decisionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindEqualTo(
    CollectionDecisionKind value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindGreaterThan(
    CollectionDecisionKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindLessThan(
    CollectionDecisionKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindBetween(
    CollectionDecisionKind lower,
    CollectionDecisionKind upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'kind',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      kindContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      kindMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'kind',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> kindIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'reason',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'reason',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'reason',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'reason',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'reason',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'reason',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'reason',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'reason',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      reasonContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'reason',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      reasonMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'reason',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'reason',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> reasonIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'reason',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'relatedCollectionId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'relatedCollectionId',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'relatedCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'relatedCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'relatedCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'relatedCollectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'relatedCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'relatedCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      relatedCollectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'relatedCollectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      relatedCollectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'relatedCollectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'relatedCollectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> relatedCollectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'relatedCollectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'revision',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'revision',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'revision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      revisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
          QAfterFilterCondition>
      revisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'revision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord,
      QAfterFilterCondition> revisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'revision',
        value: '',
      ));
    });
  }
}

extension CollectionDecisionRecordQueryObject on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QFilterCondition> {}

extension CollectionDecisionRecordQueryLinks on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QFilterCondition> {}

extension CollectionDecisionRecordQuerySortBy on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QSortBy> {
  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByDecisionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'decisionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByDecisionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'decisionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByReason() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reason', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByReasonDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reason', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByRelatedCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'relatedCollectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByRelatedCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'relatedCollectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      sortByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }
}

extension CollectionDecisionRecordQuerySortThenBy on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QSortThenBy> {
  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByAnchorId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByAnchorIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'anchorId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByDecisionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'decisionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByDecisionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'decisionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByReason() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reason', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByReasonDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reason', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByRelatedCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'relatedCollectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByRelatedCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'relatedCollectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QAfterSortBy>
      thenByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }
}

extension CollectionDecisionRecordQueryWhereDistinct on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QDistinct> {
  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByAnchorId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'anchorId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'collectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'createdAt');
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByDecisionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'decisionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByKind({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'kind', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByReason({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'reason', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByRelatedCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'relatedCollectionId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionRecord, QDistinct>
      distinctByRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'revision', caseSensitive: caseSensitive);
    });
  }
}

extension CollectionDecisionRecordQueryProperty on QueryBuilder<
    CollectionDecisionRecord, CollectionDecisionRecord, QQueryProperty> {
  QueryBuilder<CollectionDecisionRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String?, QQueryOperations>
      anchorIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'anchorId');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String?, QQueryOperations>
      assetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assetId');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String?, QQueryOperations>
      collectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'collectionId');
    });
  }

  QueryBuilder<CollectionDecisionRecord, DateTime, QQueryOperations>
      createdAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'createdAt');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String, QQueryOperations>
      decisionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'decisionId');
    });
  }

  QueryBuilder<CollectionDecisionRecord, CollectionDecisionKind,
      QQueryOperations> kindProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'kind');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String?, QQueryOperations>
      reasonProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'reason');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String?, QQueryOperations>
      relatedCollectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'relatedCollectionId');
    });
  }

  QueryBuilder<CollectionDecisionRecord, String?, QQueryOperations>
      revisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'revision');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionProjectionRecordCollection on Isar {
  IsarCollection<CollectionProjectionRecord> get collectionProjectionRecords =>
      this.collection();
}

const CollectionProjectionRecordSchema = CollectionSchema(
  name: r'CollectionProjectionRecord',
  id: -4333902652348259548,
  properties: {
    r'assetId': PropertySchema(
      id: 0,
      name: r'assetId',
      type: IsarType.string,
    ),
    r'collectionId': PropertySchema(
      id: 1,
      name: r'collectionId',
      type: IsarType.string,
    ),
    r'key': PropertySchema(
      id: 2,
      name: r'key',
      type: IsarType.string,
    ),
    r'kind': PropertySchema(
      id: 3,
      name: r'kind',
      type: IsarType.string,
      enumMap: _CollectionProjectionRecordkindEnumValueMap,
    ),
    r'mediaId': PropertySchema(
      id: 4,
      name: r'mediaId',
      type: IsarType.string,
    ),
    r'payload': PropertySchema(
      id: 5,
      name: r'payload',
      type: IsarType.string,
    ),
    r'profileId': PropertySchema(
      id: 6,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'projectionId': PropertySchema(
      id: 7,
      name: r'projectionId',
      type: IsarType.string,
    ),
    r'recipe': PropertySchema(
      id: 8,
      name: r'recipe',
      type: IsarType.string,
    ),
    r'revision': PropertySchema(
      id: 9,
      name: r'revision',
      type: IsarType.string,
    ),
    r'updatedAt': PropertySchema(
      id: 10,
      name: r'updatedAt',
      type: IsarType.dateTime,
    )
  },
  estimateSize: _collectionProjectionRecordEstimateSize,
  serialize: _collectionProjectionRecordSerialize,
  deserialize: _collectionProjectionRecordDeserialize,
  deserializeProp: _collectionProjectionRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'projectionId': IndexSchema(
      id: 2018402644636811971,
      name: r'projectionId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'projectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'key': IndexSchema(
      id: -4906094122524121629,
      name: r'key',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'key',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'assetId': IndexSchema(
      id: 174362542210192109,
      name: r'assetId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'assetId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'collectionId': IndexSchema(
      id: -7489395134515229581,
      name: r'collectionId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'collectionId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionProjectionRecordGetId,
  getLinks: _collectionProjectionRecordGetLinks,
  attach: _collectionProjectionRecordAttach,
  version: '3.1.0+1',
);

int _collectionProjectionRecordEstimateSize(
  CollectionProjectionRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  {
    final value = object.assetId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.collectionId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.key.length * 3;
  bytesCount += 3 + object.kind.name.length * 3;
  {
    final value = object.mediaId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.payload.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  bytesCount += 3 + object.projectionId.length * 3;
  bytesCount += 3 + object.recipe.length * 3;
  {
    final value = object.revision;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  return bytesCount;
}

void _collectionProjectionRecordSerialize(
  CollectionProjectionRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.assetId);
  writer.writeString(offsets[1], object.collectionId);
  writer.writeString(offsets[2], object.key);
  writer.writeString(offsets[3], object.kind.name);
  writer.writeString(offsets[4], object.mediaId);
  writer.writeString(offsets[5], object.payload);
  writer.writeString(offsets[6], object.profileId);
  writer.writeString(offsets[7], object.projectionId);
  writer.writeString(offsets[8], object.recipe);
  writer.writeString(offsets[9], object.revision);
  writer.writeDateTime(offsets[10], object.updatedAt);
}

CollectionProjectionRecord _collectionProjectionRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionProjectionRecord(
    assetId: reader.readStringOrNull(offsets[0]),
    collectionId: reader.readStringOrNull(offsets[1]),
    key: reader.readString(offsets[2]),
    kind: _CollectionProjectionRecordkindValueEnumMap[
            reader.readStringOrNull(offsets[3])] ??
        CollectionProjectionKind.subjectClassification,
    mediaId: reader.readStringOrNull(offsets[4]),
    payload: reader.readString(offsets[5]),
    profileId: reader.readString(offsets[6]),
    projectionId: reader.readString(offsets[7]),
    recipe: reader.readString(offsets[8]),
    revision: reader.readStringOrNull(offsets[9]),
    updatedAt: reader.readDateTime(offsets[10]),
  );
  object.id = id;
  return object;
}

P _collectionProjectionRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readStringOrNull(offset)) as P;
    case 1:
      return (reader.readStringOrNull(offset)) as P;
    case 2:
      return (reader.readString(offset)) as P;
    case 3:
      return (_CollectionProjectionRecordkindValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionProjectionKind.subjectClassification) as P;
    case 4:
      return (reader.readStringOrNull(offset)) as P;
    case 5:
      return (reader.readString(offset)) as P;
    case 6:
      return (reader.readString(offset)) as P;
    case 7:
      return (reader.readString(offset)) as P;
    case 8:
      return (reader.readString(offset)) as P;
    case 9:
      return (reader.readStringOrNull(offset)) as P;
    case 10:
      return (reader.readDateTime(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionProjectionRecordkindEnumValueMap = {
  r'subjectClassification': r'subjectClassification',
  r'subjectSuggestion': r'subjectSuggestion',
  r'personSuggestion': r'personSuggestion',
  r'faceGroupSummary': r'faceGroupSummary',
  r'peopleIndexMetadata': r'peopleIndexMetadata',
  r'collectionCandidate': r'collectionCandidate',
};
const _CollectionProjectionRecordkindValueEnumMap = {
  r'subjectClassification': CollectionProjectionKind.subjectClassification,
  r'subjectSuggestion': CollectionProjectionKind.subjectSuggestion,
  r'personSuggestion': CollectionProjectionKind.personSuggestion,
  r'faceGroupSummary': CollectionProjectionKind.faceGroupSummary,
  r'peopleIndexMetadata': CollectionProjectionKind.peopleIndexMetadata,
  r'collectionCandidate': CollectionProjectionKind.collectionCandidate,
};

Id _collectionProjectionRecordGetId(CollectionProjectionRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionProjectionRecordGetLinks(
    CollectionProjectionRecord object) {
  return [];
}

void _collectionProjectionRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionProjectionRecord object) {
  object.id = id;
}

extension CollectionProjectionRecordByIndex
    on IsarCollection<CollectionProjectionRecord> {
  Future<CollectionProjectionRecord?> getByProjectionId(String projectionId) {
    return getByIndex(r'projectionId', [projectionId]);
  }

  CollectionProjectionRecord? getByProjectionIdSync(String projectionId) {
    return getByIndexSync(r'projectionId', [projectionId]);
  }

  Future<bool> deleteByProjectionId(String projectionId) {
    return deleteByIndex(r'projectionId', [projectionId]);
  }

  bool deleteByProjectionIdSync(String projectionId) {
    return deleteByIndexSync(r'projectionId', [projectionId]);
  }

  Future<List<CollectionProjectionRecord?>> getAllByProjectionId(
      List<String> projectionIdValues) {
    final values = projectionIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'projectionId', values);
  }

  List<CollectionProjectionRecord?> getAllByProjectionIdSync(
      List<String> projectionIdValues) {
    final values = projectionIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'projectionId', values);
  }

  Future<int> deleteAllByProjectionId(List<String> projectionIdValues) {
    final values = projectionIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'projectionId', values);
  }

  int deleteAllByProjectionIdSync(List<String> projectionIdValues) {
    final values = projectionIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'projectionId', values);
  }

  Future<Id> putByProjectionId(CollectionProjectionRecord object) {
    return putByIndex(r'projectionId', object);
  }

  Id putByProjectionIdSync(CollectionProjectionRecord object,
      {bool saveLinks = true}) {
    return putByIndexSync(r'projectionId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByProjectionId(
      List<CollectionProjectionRecord> objects) {
    return putAllByIndex(r'projectionId', objects);
  }

  List<Id> putAllByProjectionIdSync(List<CollectionProjectionRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'projectionId', objects, saveLinks: saveLinks);
  }
}

extension CollectionProjectionRecordQueryWhereSort on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QWhere> {
  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension CollectionProjectionRecordQueryWhere on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QWhereClause> {
  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> projectionIdEqualTo(String projectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'projectionId',
        value: [projectionId],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> projectionIdNotEqualTo(String projectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'projectionId',
              lower: [],
              upper: [projectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'projectionId',
              lower: [projectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'projectionId',
              lower: [projectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'projectionId',
              lower: [],
              upper: [projectionId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> keyEqualTo(String key) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'key',
        value: [key],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> keyNotEqualTo(String key) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'key',
              lower: [],
              upper: [key],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'key',
              lower: [key],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'key',
              lower: [key],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'key',
              lower: [],
              upper: [key],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> assetIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [null],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> assetIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'assetId',
        lower: [null],
        includeLower: false,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> assetIdEqualTo(String? assetId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'assetId',
        value: [assetId],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> assetIdNotEqualTo(String? assetId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [assetId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'assetId',
              lower: [],
              upper: [assetId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> collectionIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [null],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> collectionIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.between(
        indexName: r'collectionId',
        lower: [null],
        includeLower: false,
        upper: [],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> collectionIdEqualTo(String? collectionId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'collectionId',
        value: [collectionId],
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterWhereClause> collectionIdNotEqualTo(String? collectionId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [collectionId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'collectionId',
              lower: [],
              upper: [collectionId],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionProjectionRecordQueryFilter on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QFilterCondition> {
  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'assetId',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'assetId',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'assetId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      assetIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'assetId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      assetIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'assetId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> assetIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'assetId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'collectionId',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'collectionId',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'collectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      collectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'collectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      collectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'collectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> collectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'collectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'key',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'key',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'key',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'key',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'key',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'key',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      keyContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'key',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      keyMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'key',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'key',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> keyIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'key',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindEqualTo(
    CollectionProjectionKind value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindGreaterThan(
    CollectionProjectionKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindLessThan(
    CollectionProjectionKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindBetween(
    CollectionProjectionKind lower,
    CollectionProjectionKind upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'kind',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      kindContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      kindMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'kind',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> kindIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'mediaId',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'mediaId',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'mediaId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      mediaIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'mediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      mediaIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'mediaId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'mediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> mediaIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'mediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'payload',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'payload',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'payload',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'payload',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'payload',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'payload',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      payloadContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'payload',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      payloadMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'payload',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'payload',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> payloadIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'payload',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'projectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'projectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'projectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'projectionId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'projectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'projectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      projectionIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'projectionId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      projectionIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'projectionId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'projectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> projectionIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'projectionId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'recipe',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      recipeContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'recipe',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      recipeMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'recipe',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'recipe',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> recipeIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'recipe',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'revision',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'revision',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'revision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      revisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'revision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
          QAfterFilterCondition>
      revisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'revision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> revisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'revision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> updatedAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> updatedAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> updatedAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterFilterCondition> updatedAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'updatedAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }
}

extension CollectionProjectionRecordQueryObject on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QFilterCondition> {}

extension CollectionProjectionRecordQueryLinks on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QFilterCondition> {}

extension CollectionProjectionRecordQuerySortBy on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QSortBy> {
  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByKey() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByKeyDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByPayload() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'payload', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByPayloadDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'payload', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByProjectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'projectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByProjectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'projectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByRecipe() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByRecipeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> sortByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionProjectionRecordQuerySortThenBy on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QSortThenBy> {
  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByAssetId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByAssetIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'assetId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByCollectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByCollectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'collectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByKey() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByKeyDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'mediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByPayload() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'payload', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByPayloadDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'payload', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByProjectionId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'projectionId', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByProjectionIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'projectionId', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByRecipe() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByRecipeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'recipe', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'revision', Sort.desc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QAfterSortBy> thenByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionProjectionRecordQueryWhereDistinct on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QDistinct> {
  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByAssetId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'assetId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByCollectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'collectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByKey({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'key', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByKind({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'kind', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByMediaId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'mediaId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByPayload({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'payload', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByProjectionId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'projectionId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByRecipe({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'recipe', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'revision', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionRecord,
      QDistinct> distinctByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'updatedAt');
    });
  }
}

extension CollectionProjectionRecordQueryProperty on QueryBuilder<
    CollectionProjectionRecord, CollectionProjectionRecord, QQueryProperty> {
  QueryBuilder<CollectionProjectionRecord, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String?, QQueryOperations>
      assetIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'assetId');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String?, QQueryOperations>
      collectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'collectionId');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String, QQueryOperations>
      keyProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'key');
    });
  }

  QueryBuilder<CollectionProjectionRecord, CollectionProjectionKind,
      QQueryOperations> kindProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'kind');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String?, QQueryOperations>
      mediaIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'mediaId');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String, QQueryOperations>
      payloadProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'payload');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String, QQueryOperations>
      projectionIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'projectionId');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String, QQueryOperations>
      recipeProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'recipe');
    });
  }

  QueryBuilder<CollectionProjectionRecord, String?, QQueryOperations>
      revisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'revision');
    });
  }

  QueryBuilder<CollectionProjectionRecord, DateTime, QQueryOperations>
      updatedAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'updatedAt');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionAnalysisJobRecordCollection on Isar {
  IsarCollection<CollectionAnalysisJobRecord>
      get collectionAnalysisJobRecords => this.collection();
}

const CollectionAnalysisJobRecordSchema = CollectionSchema(
  name: r'CollectionAnalysisJobRecord',
  id: 5699042209855357049,
  properties: {
    r'completedCount': PropertySchema(
      id: 0,
      name: r'completedCount',
      type: IsarType.long,
    ),
    r'createdAt': PropertySchema(
      id: 1,
      name: r'createdAt',
      type: IsarType.dateTime,
    ),
    r'cursor': PropertySchema(
      id: 2,
      name: r'cursor',
      type: IsarType.string,
    ),
    r'errorMessage': PropertySchema(
      id: 3,
      name: r'errorMessage',
      type: IsarType.string,
    ),
    r'errorStage': PropertySchema(
      id: 4,
      name: r'errorStage',
      type: IsarType.string,
    ),
    r'excludedCount': PropertySchema(
      id: 5,
      name: r'excludedCount',
      type: IsarType.long,
    ),
    r'failedCount': PropertySchema(
      id: 6,
      name: r'failedCount',
      type: IsarType.long,
    ),
    r'jobId': PropertySchema(
      id: 7,
      name: r'jobId',
      type: IsarType.string,
    ),
    r'kind': PropertySchema(
      id: 8,
      name: r'kind',
      type: IsarType.string,
      enumMap: _CollectionAnalysisJobRecordkindEnumValueMap,
    ),
    r'lowQualityCount': PropertySchema(
      id: 9,
      name: r'lowQualityCount',
      type: IsarType.long,
    ),
    r'noFaceCount': PropertySchema(
      id: 10,
      name: r'noFaceCount',
      type: IsarType.long,
    ),
    r'profileId': PropertySchema(
      id: 11,
      name: r'profileId',
      type: IsarType.string,
    ),
    r'retryFailed': PropertySchema(
      id: 12,
      name: r'retryFailed',
      type: IsarType.bool,
    ),
    r'reusedCount': PropertySchema(
      id: 13,
      name: r'reusedCount',
      type: IsarType.long,
    ),
    r'rootDirectoryIds': PropertySchema(
      id: 14,
      name: r'rootDirectoryIds',
      type: IsarType.stringList,
    ),
    r'scannedCount': PropertySchema(
      id: 15,
      name: r'scannedCount',
      type: IsarType.long,
    ),
    r'status': PropertySchema(
      id: 16,
      name: r'status',
      type: IsarType.string,
      enumMap: _CollectionAnalysisJobRecordstatusEnumValueMap,
    ),
    r'updatedAt': PropertySchema(
      id: 17,
      name: r'updatedAt',
      type: IsarType.dateTime,
    )
  },
  estimateSize: _collectionAnalysisJobRecordEstimateSize,
  serialize: _collectionAnalysisJobRecordSerialize,
  deserialize: _collectionAnalysisJobRecordDeserialize,
  deserializeProp: _collectionAnalysisJobRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'jobId': IndexSchema(
      id: 7916160552736803877,
      name: r'jobId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'jobId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileId': IndexSchema(
      id: 6052971939042612300,
      name: r'profileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'rootDirectoryIds': IndexSchema(
      id: 4494083230411193938,
      name: r'rootDirectoryIds',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'rootDirectoryIds',
          type: IndexType.hashElements,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionAnalysisJobRecordGetId,
  getLinks: _collectionAnalysisJobRecordGetLinks,
  attach: _collectionAnalysisJobRecordAttach,
  version: '3.1.0+1',
);

int _collectionAnalysisJobRecordEstimateSize(
  CollectionAnalysisJobRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  {
    final value = object.cursor;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.errorMessage;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.errorStage;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.jobId.length * 3;
  bytesCount += 3 + object.kind.name.length * 3;
  bytesCount += 3 + object.profileId.length * 3;
  bytesCount += 3 + object.rootDirectoryIds.length * 3;
  {
    for (var i = 0; i < object.rootDirectoryIds.length; i++) {
      final value = object.rootDirectoryIds[i];
      bytesCount += value.length * 3;
    }
  }
  bytesCount += 3 + object.status.name.length * 3;
  return bytesCount;
}

void _collectionAnalysisJobRecordSerialize(
  CollectionAnalysisJobRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeLong(offsets[0], object.completedCount);
  writer.writeDateTime(offsets[1], object.createdAt);
  writer.writeString(offsets[2], object.cursor);
  writer.writeString(offsets[3], object.errorMessage);
  writer.writeString(offsets[4], object.errorStage);
  writer.writeLong(offsets[5], object.excludedCount);
  writer.writeLong(offsets[6], object.failedCount);
  writer.writeString(offsets[7], object.jobId);
  writer.writeString(offsets[8], object.kind.name);
  writer.writeLong(offsets[9], object.lowQualityCount);
  writer.writeLong(offsets[10], object.noFaceCount);
  writer.writeString(offsets[11], object.profileId);
  writer.writeBool(offsets[12], object.retryFailed);
  writer.writeLong(offsets[13], object.reusedCount);
  writer.writeStringList(offsets[14], object.rootDirectoryIds);
  writer.writeLong(offsets[15], object.scannedCount);
  writer.writeString(offsets[16], object.status.name);
  writer.writeDateTime(offsets[17], object.updatedAt);
}

CollectionAnalysisJobRecord _collectionAnalysisJobRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionAnalysisJobRecord(
    completedCount: reader.readLong(offsets[0]),
    createdAt: reader.readDateTime(offsets[1]),
    cursor: reader.readStringOrNull(offsets[2]),
    errorMessage: reader.readStringOrNull(offsets[3]),
    errorStage: reader.readStringOrNull(offsets[4]),
    excludedCount: reader.readLong(offsets[5]),
    failedCount: reader.readLong(offsets[6]),
    jobId: reader.readString(offsets[7]),
    kind: _CollectionAnalysisJobRecordkindValueEnumMap[
            reader.readStringOrNull(offsets[8])] ??
        CollectionAnalysisJobKind.subjects,
    lowQualityCount: reader.readLong(offsets[9]),
    noFaceCount: reader.readLong(offsets[10]),
    profileId: reader.readString(offsets[11]),
    retryFailed: reader.readBool(offsets[12]),
    reusedCount: reader.readLong(offsets[13]),
    rootDirectoryIds: reader.readStringList(offsets[14]) ?? [],
    scannedCount: reader.readLong(offsets[15]),
    status: _CollectionAnalysisJobRecordstatusValueEnumMap[
            reader.readStringOrNull(offsets[16])] ??
        CollectionAnalysisJobStatus.queued,
    updatedAt: reader.readDateTime(offsets[17]),
  );
  object.id = id;
  return object;
}

P _collectionAnalysisJobRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readLong(offset)) as P;
    case 1:
      return (reader.readDateTime(offset)) as P;
    case 2:
      return (reader.readStringOrNull(offset)) as P;
    case 3:
      return (reader.readStringOrNull(offset)) as P;
    case 4:
      return (reader.readStringOrNull(offset)) as P;
    case 5:
      return (reader.readLong(offset)) as P;
    case 6:
      return (reader.readLong(offset)) as P;
    case 7:
      return (reader.readString(offset)) as P;
    case 8:
      return (_CollectionAnalysisJobRecordkindValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionAnalysisJobKind.subjects) as P;
    case 9:
      return (reader.readLong(offset)) as P;
    case 10:
      return (reader.readLong(offset)) as P;
    case 11:
      return (reader.readString(offset)) as P;
    case 12:
      return (reader.readBool(offset)) as P;
    case 13:
      return (reader.readLong(offset)) as P;
    case 14:
      return (reader.readStringList(offset) ?? []) as P;
    case 15:
      return (reader.readLong(offset)) as P;
    case 16:
      return (_CollectionAnalysisJobRecordstatusValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionAnalysisJobStatus.queued) as P;
    case 17:
      return (reader.readDateTime(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionAnalysisJobRecordkindEnumValueMap = {
  r'subjects': r'subjects',
  r'people': r'people',
  r'reconciliation': r'reconciliation',
};
const _CollectionAnalysisJobRecordkindValueEnumMap = {
  r'subjects': CollectionAnalysisJobKind.subjects,
  r'people': CollectionAnalysisJobKind.people,
  r'reconciliation': CollectionAnalysisJobKind.reconciliation,
};
const _CollectionAnalysisJobRecordstatusEnumValueMap = {
  r'queued': r'queued',
  r'running': r'running',
  r'paused': r'paused',
  r'completed': r'completed',
  r'failed': r'failed',
};
const _CollectionAnalysisJobRecordstatusValueEnumMap = {
  r'queued': CollectionAnalysisJobStatus.queued,
  r'running': CollectionAnalysisJobStatus.running,
  r'paused': CollectionAnalysisJobStatus.paused,
  r'completed': CollectionAnalysisJobStatus.completed,
  r'failed': CollectionAnalysisJobStatus.failed,
};

Id _collectionAnalysisJobRecordGetId(CollectionAnalysisJobRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionAnalysisJobRecordGetLinks(
    CollectionAnalysisJobRecord object) {
  return [];
}

void _collectionAnalysisJobRecordAttach(
    IsarCollection<dynamic> col, Id id, CollectionAnalysisJobRecord object) {
  object.id = id;
}

extension CollectionAnalysisJobRecordByIndex
    on IsarCollection<CollectionAnalysisJobRecord> {
  Future<CollectionAnalysisJobRecord?> getByJobId(String jobId) {
    return getByIndex(r'jobId', [jobId]);
  }

  CollectionAnalysisJobRecord? getByJobIdSync(String jobId) {
    return getByIndexSync(r'jobId', [jobId]);
  }

  Future<bool> deleteByJobId(String jobId) {
    return deleteByIndex(r'jobId', [jobId]);
  }

  bool deleteByJobIdSync(String jobId) {
    return deleteByIndexSync(r'jobId', [jobId]);
  }

  Future<List<CollectionAnalysisJobRecord?>> getAllByJobId(
      List<String> jobIdValues) {
    final values = jobIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'jobId', values);
  }

  List<CollectionAnalysisJobRecord?> getAllByJobIdSync(
      List<String> jobIdValues) {
    final values = jobIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'jobId', values);
  }

  Future<int> deleteAllByJobId(List<String> jobIdValues) {
    final values = jobIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'jobId', values);
  }

  int deleteAllByJobIdSync(List<String> jobIdValues) {
    final values = jobIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'jobId', values);
  }

  Future<Id> putByJobId(CollectionAnalysisJobRecord object) {
    return putByIndex(r'jobId', object);
  }

  Id putByJobIdSync(CollectionAnalysisJobRecord object,
      {bool saveLinks = true}) {
    return putByIndexSync(r'jobId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByJobId(List<CollectionAnalysisJobRecord> objects) {
    return putAllByIndex(r'jobId', objects);
  }

  List<Id> putAllByJobIdSync(List<CollectionAnalysisJobRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'jobId', objects, saveLinks: saveLinks);
  }
}

extension CollectionAnalysisJobRecordQueryWhereSort on QueryBuilder<
    CollectionAnalysisJobRecord, CollectionAnalysisJobRecord, QWhere> {
  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension CollectionAnalysisJobRecordQueryWhere on QueryBuilder<
    CollectionAnalysisJobRecord, CollectionAnalysisJobRecord, QWhereClause> {
  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> jobIdEqualTo(String jobId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'jobId',
        value: [jobId],
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> jobIdNotEqualTo(String jobId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'jobId',
              lower: [],
              upper: [jobId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'jobId',
              lower: [jobId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'jobId',
              lower: [jobId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'jobId',
              lower: [],
              upper: [jobId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> profileIdEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileId',
        value: [profileId],
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterWhereClause> profileIdNotEqualTo(String profileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [profileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileId',
              lower: [],
              upper: [profileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterWhereClause>
      rootDirectoryIdsElementEqualTo(String rootDirectoryIdsElement) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'rootDirectoryIds',
        value: [rootDirectoryIdsElement],
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterWhereClause>
      rootDirectoryIdsElementNotEqualTo(String rootDirectoryIdsElement) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'rootDirectoryIds',
              lower: [],
              upper: [rootDirectoryIdsElement],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'rootDirectoryIds',
              lower: [rootDirectoryIdsElement],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'rootDirectoryIds',
              lower: [rootDirectoryIdsElement],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'rootDirectoryIds',
              lower: [],
              upper: [rootDirectoryIdsElement],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionAnalysisJobRecordQueryFilter on QueryBuilder<
    CollectionAnalysisJobRecord,
    CollectionAnalysisJobRecord,
    QFilterCondition> {
  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> completedCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'completedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> completedCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'completedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> completedCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'completedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> completedCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'completedCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> createdAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'createdAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'cursor',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'cursor',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'cursor',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'cursor',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'cursor',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'cursor',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'cursor',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'cursor',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      cursorContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'cursor',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      cursorMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'cursor',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'cursor',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> cursorIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'cursor',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'errorMessage',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'errorMessage',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'errorMessage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'errorMessage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'errorMessage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'errorMessage',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'errorMessage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'errorMessage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      errorMessageContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'errorMessage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      errorMessageMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'errorMessage',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'errorMessage',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorMessageIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'errorMessage',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'errorStage',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'errorStage',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'errorStage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'errorStage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'errorStage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'errorStage',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'errorStage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'errorStage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      errorStageContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'errorStage',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      errorStageMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'errorStage',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'errorStage',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> errorStageIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'errorStage',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> excludedCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'excludedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> excludedCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'excludedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> excludedCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'excludedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> excludedCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'excludedCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> failedCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'failedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> failedCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'failedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> failedCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'failedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> failedCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'failedCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'jobId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'jobId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'jobId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'jobId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'jobId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'jobId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      jobIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'jobId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      jobIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'jobId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'jobId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> jobIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'jobId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindEqualTo(
    CollectionAnalysisJobKind value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindGreaterThan(
    CollectionAnalysisJobKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindLessThan(
    CollectionAnalysisJobKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindBetween(
    CollectionAnalysisJobKind lower,
    CollectionAnalysisJobKind upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'kind',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      kindContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'kind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      kindMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'kind',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> kindIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'kind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> lowQualityCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'lowQualityCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> lowQualityCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'lowQualityCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> lowQualityCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'lowQualityCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> lowQualityCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'lowQualityCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> noFaceCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'noFaceCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> noFaceCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'noFaceCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> noFaceCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'noFaceCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> noFaceCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'noFaceCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      profileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      profileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> profileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> retryFailedEqualTo(bool value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'retryFailed',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> reusedCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'reusedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> reusedCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'reusedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> reusedCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'reusedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> reusedCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'reusedCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'rootDirectoryIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'rootDirectoryIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'rootDirectoryIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'rootDirectoryIds',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'rootDirectoryIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'rootDirectoryIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      rootDirectoryIdsElementContains(String value,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'rootDirectoryIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      rootDirectoryIdsElementMatches(String pattern,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'rootDirectoryIds',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'rootDirectoryIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsElementIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'rootDirectoryIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'rootDirectoryIds',
        length,
        true,
        length,
        true,
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'rootDirectoryIds',
        0,
        true,
        0,
        true,
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'rootDirectoryIds',
        0,
        false,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsLengthLessThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'rootDirectoryIds',
        0,
        true,
        length,
        include,
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsLengthGreaterThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'rootDirectoryIds',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> rootDirectoryIdsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'rootDirectoryIds',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> scannedCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'scannedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> scannedCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'scannedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> scannedCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'scannedCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> scannedCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'scannedCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusEqualTo(
    CollectionAnalysisJobStatus value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusGreaterThan(
    CollectionAnalysisJobStatus value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusLessThan(
    CollectionAnalysisJobStatus value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusBetween(
    CollectionAnalysisJobStatus lower,
    CollectionAnalysisJobStatus upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'status',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      statusContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
          QAfterFilterCondition>
      statusMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'status',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'status',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> statusIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'status',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> updatedAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> updatedAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> updatedAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterFilterCondition> updatedAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'updatedAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }
}

extension CollectionAnalysisJobRecordQueryObject on QueryBuilder<
    CollectionAnalysisJobRecord,
    CollectionAnalysisJobRecord,
    QFilterCondition> {}

extension CollectionAnalysisJobRecordQueryLinks on QueryBuilder<
    CollectionAnalysisJobRecord,
    CollectionAnalysisJobRecord,
    QFilterCondition> {}

extension CollectionAnalysisJobRecordQuerySortBy on QueryBuilder<
    CollectionAnalysisJobRecord, CollectionAnalysisJobRecord, QSortBy> {
  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByCompletedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'completedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByCompletedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'completedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByCursor() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'cursor', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByCursorDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'cursor', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByErrorMessage() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorMessage', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByErrorMessageDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorMessage', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByErrorStage() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorStage', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByErrorStageDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorStage', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByExcludedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'excludedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByExcludedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'excludedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByFailedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'failedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByFailedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'failedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByJobId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'jobId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByJobIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'jobId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByLowQualityCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lowQualityCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByLowQualityCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lowQualityCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByNoFaceCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'noFaceCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByNoFaceCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'noFaceCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByRetryFailed() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'retryFailed', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByRetryFailedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'retryFailed', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByReusedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reusedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByReusedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reusedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByScannedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scannedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByScannedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scannedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByStatus() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByStatusDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> sortByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionAnalysisJobRecordQuerySortThenBy on QueryBuilder<
    CollectionAnalysisJobRecord, CollectionAnalysisJobRecord, QSortThenBy> {
  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByCompletedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'completedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByCompletedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'completedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByCursor() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'cursor', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByCursorDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'cursor', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByErrorMessage() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorMessage', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByErrorMessageDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorMessage', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByErrorStage() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorStage', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByErrorStageDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'errorStage', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByExcludedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'excludedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByExcludedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'excludedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByFailedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'failedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByFailedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'failedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByJobId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'jobId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByJobIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'jobId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByLowQualityCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lowQualityCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByLowQualityCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lowQualityCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByNoFaceCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'noFaceCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByNoFaceCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'noFaceCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'profileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByRetryFailed() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'retryFailed', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByRetryFailedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'retryFailed', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByReusedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reusedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByReusedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'reusedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByScannedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scannedCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByScannedCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scannedCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByStatus() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByStatusDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.desc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QAfterSortBy> thenByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionAnalysisJobRecordQueryWhereDistinct on QueryBuilder<
    CollectionAnalysisJobRecord, CollectionAnalysisJobRecord, QDistinct> {
  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByCompletedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'completedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'createdAt');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByCursor({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'cursor', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByErrorMessage({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'errorMessage', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByErrorStage({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'errorStage', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByExcludedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'excludedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByFailedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'failedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByJobId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'jobId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByKind({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'kind', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByLowQualityCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'lowQualityCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByNoFaceCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'noFaceCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByRetryFailed() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'retryFailed');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByReusedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'reusedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByRootDirectoryIds() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'rootDirectoryIds');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByScannedCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'scannedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByStatus({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'status', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobRecord,
      QDistinct> distinctByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'updatedAt');
    });
  }
}

extension CollectionAnalysisJobRecordQueryProperty on QueryBuilder<
    CollectionAnalysisJobRecord, CollectionAnalysisJobRecord, QQueryProperty> {
  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      completedCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'completedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, DateTime, QQueryOperations>
      createdAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'createdAt');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, String?, QQueryOperations>
      cursorProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'cursor');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, String?, QQueryOperations>
      errorMessageProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'errorMessage');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, String?, QQueryOperations>
      errorStageProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'errorStage');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      excludedCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'excludedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      failedCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'failedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, String, QQueryOperations>
      jobIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'jobId');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobKind,
      QQueryOperations> kindProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'kind');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      lowQualityCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'lowQualityCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      noFaceCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'noFaceCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, String, QQueryOperations>
      profileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileId');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, bool, QQueryOperations>
      retryFailedProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'retryFailed');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      reusedCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'reusedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, List<String>, QQueryOperations>
      rootDirectoryIdsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'rootDirectoryIds');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, int, QQueryOperations>
      scannedCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'scannedCount');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, CollectionAnalysisJobStatus,
      QQueryOperations> statusProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'status');
    });
  }

  QueryBuilder<CollectionAnalysisJobRecord, DateTime, QQueryOperations>
      updatedAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'updatedAt');
    });
  }
}

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types

extension GetCollectionTransferJournalRecordCollection on Isar {
  IsarCollection<CollectionTransferJournalRecord>
      get collectionTransferJournalRecords => this.collection();
}

const CollectionTransferJournalRecordSchema = CollectionSchema(
  name: r'CollectionTransferJournalRecord',
  id: 2676562476704743200,
  properties: {
    r'affectedAssetIds': PropertySchema(
      id: 0,
      name: r'affectedAssetIds',
      type: IsarType.stringList,
    ),
    r'attemptCount': PropertySchema(
      id: 1,
      name: r'attemptCount',
      type: IsarType.long,
    ),
    r'createdAt': PropertySchema(
      id: 2,
      name: r'createdAt',
      type: IsarType.dateTime,
    ),
    r'destinationBookmarkData': PropertySchema(
      id: 3,
      name: r'destinationBookmarkData',
      type: IsarType.string,
    ),
    r'destinationMediaId': PropertySchema(
      id: 4,
      name: r'destinationMediaId',
      type: IsarType.string,
    ),
    r'destinationMetadata': PropertySchema(
      id: 5,
      name: r'destinationMetadata',
      type: IsarType.string,
    ),
    r'destinationPath': PropertySchema(
      id: 6,
      name: r'destinationPath',
      type: IsarType.string,
    ),
    r'destinationRevision': PropertySchema(
      id: 7,
      name: r'destinationRevision',
      type: IsarType.string,
    ),
    r'initiatingProfileId': PropertySchema(
      id: 8,
      name: r'initiatingProfileId',
      type: IsarType.string,
    ),
    r'lastError': PropertySchema(
      id: 9,
      name: r'lastError',
      type: IsarType.string,
    ),
    r'operationId': PropertySchema(
      id: 10,
      name: r'operationId',
      type: IsarType.string,
    ),
    r'profileIds': PropertySchema(
      id: 11,
      name: r'profileIds',
      type: IsarType.stringList,
    ),
    r'sourceBookmarkData': PropertySchema(
      id: 12,
      name: r'sourceBookmarkData',
      type: IsarType.string,
    ),
    r'sourceMediaId': PropertySchema(
      id: 13,
      name: r'sourceMediaId',
      type: IsarType.string,
    ),
    r'sourceMetadata': PropertySchema(
      id: 14,
      name: r'sourceMetadata',
      type: IsarType.string,
    ),
    r'sourcePath': PropertySchema(
      id: 15,
      name: r'sourcePath',
      type: IsarType.string,
    ),
    r'sourceRevision': PropertySchema(
      id: 16,
      name: r'sourceRevision',
      type: IsarType.string,
    ),
    r'status': PropertySchema(
      id: 17,
      name: r'status',
      type: IsarType.string,
      enumMap: _CollectionTransferJournalRecordstatusEnumValueMap,
    ),
    r'transferKind': PropertySchema(
      id: 18,
      name: r'transferKind',
      type: IsarType.string,
      enumMap: _CollectionTransferJournalRecordtransferKindEnumValueMap,
    ),
    r'updatedAt': PropertySchema(
      id: 19,
      name: r'updatedAt',
      type: IsarType.dateTime,
    )
  },
  estimateSize: _collectionTransferJournalRecordEstimateSize,
  serialize: _collectionTransferJournalRecordSerialize,
  deserialize: _collectionTransferJournalRecordDeserialize,
  deserializeProp: _collectionTransferJournalRecordDeserializeProp,
  idName: r'id',
  indexes: {
    r'operationId': IndexSchema(
      id: 7498062369325286803,
      name: r'operationId',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'operationId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'initiatingProfileId': IndexSchema(
      id: 8466882111124328708,
      name: r'initiatingProfileId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'initiatingProfileId',
          type: IndexType.hash,
          caseSensitive: true,
        )
      ],
    ),
    r'profileIds': IndexSchema(
      id: 6919599516662978525,
      name: r'profileIds',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'profileIds',
          type: IndexType.hashElements,
          caseSensitive: true,
        )
      ],
    ),
    r'affectedAssetIds': IndexSchema(
      id: -8058954702268065464,
      name: r'affectedAssetIds',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'affectedAssetIds',
          type: IndexType.hashElements,
          caseSensitive: true,
        )
      ],
    )
  },
  links: {},
  embeddedSchemas: {},
  getId: _collectionTransferJournalRecordGetId,
  getLinks: _collectionTransferJournalRecordGetLinks,
  attach: _collectionTransferJournalRecordAttach,
  version: '3.1.0+1',
);

int _collectionTransferJournalRecordEstimateSize(
  CollectionTransferJournalRecord object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.affectedAssetIds.length * 3;
  {
    for (var i = 0; i < object.affectedAssetIds.length; i++) {
      final value = object.affectedAssetIds[i];
      bytesCount += value.length * 3;
    }
  }
  {
    final value = object.destinationBookmarkData;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.destinationMediaId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.destinationMetadata;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.destinationPath.length * 3;
  {
    final value = object.destinationRevision;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.initiatingProfileId.length * 3;
  {
    final value = object.lastError;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.operationId.length * 3;
  bytesCount += 3 + object.profileIds.length * 3;
  {
    for (var i = 0; i < object.profileIds.length; i++) {
      final value = object.profileIds[i];
      bytesCount += value.length * 3;
    }
  }
  {
    final value = object.sourceBookmarkData;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.sourceMediaId;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  {
    final value = object.sourceMetadata;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.sourcePath.length * 3;
  {
    final value = object.sourceRevision;
    if (value != null) {
      bytesCount += 3 + value.length * 3;
    }
  }
  bytesCount += 3 + object.status.name.length * 3;
  bytesCount += 3 + object.transferKind.name.length * 3;
  return bytesCount;
}

void _collectionTransferJournalRecordSerialize(
  CollectionTransferJournalRecord object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeStringList(offsets[0], object.affectedAssetIds);
  writer.writeLong(offsets[1], object.attemptCount);
  writer.writeDateTime(offsets[2], object.createdAt);
  writer.writeString(offsets[3], object.destinationBookmarkData);
  writer.writeString(offsets[4], object.destinationMediaId);
  writer.writeString(offsets[5], object.destinationMetadata);
  writer.writeString(offsets[6], object.destinationPath);
  writer.writeString(offsets[7], object.destinationRevision);
  writer.writeString(offsets[8], object.initiatingProfileId);
  writer.writeString(offsets[9], object.lastError);
  writer.writeString(offsets[10], object.operationId);
  writer.writeStringList(offsets[11], object.profileIds);
  writer.writeString(offsets[12], object.sourceBookmarkData);
  writer.writeString(offsets[13], object.sourceMediaId);
  writer.writeString(offsets[14], object.sourceMetadata);
  writer.writeString(offsets[15], object.sourcePath);
  writer.writeString(offsets[16], object.sourceRevision);
  writer.writeString(offsets[17], object.status.name);
  writer.writeString(offsets[18], object.transferKind.name);
  writer.writeDateTime(offsets[19], object.updatedAt);
}

CollectionTransferJournalRecord _collectionTransferJournalRecordDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = CollectionTransferJournalRecord(
    affectedAssetIds: reader.readStringList(offsets[0]) ?? const <String>[],
    attemptCount: reader.readLong(offsets[1]),
    createdAt: reader.readDateTime(offsets[2]),
    destinationBookmarkData: reader.readStringOrNull(offsets[3]),
    destinationMediaId: reader.readStringOrNull(offsets[4]),
    destinationMetadata: reader.readStringOrNull(offsets[5]),
    destinationPath: reader.readString(offsets[6]),
    destinationRevision: reader.readStringOrNull(offsets[7]),
    initiatingProfileId: reader.readString(offsets[8]),
    lastError: reader.readStringOrNull(offsets[9]),
    operationId: reader.readString(offsets[10]),
    profileIds: reader.readStringList(offsets[11]) ?? [],
    sourceBookmarkData: reader.readStringOrNull(offsets[12]),
    sourceMediaId: reader.readStringOrNull(offsets[13]),
    sourceMetadata: reader.readStringOrNull(offsets[14]),
    sourcePath: reader.readString(offsets[15]),
    sourceRevision: reader.readStringOrNull(offsets[16]),
    status: _CollectionTransferJournalRecordstatusValueEnumMap[
            reader.readStringOrNull(offsets[17])] ??
        CollectionTransferStatus.prepared,
    transferKind: _CollectionTransferJournalRecordtransferKindValueEnumMap[
            reader.readStringOrNull(offsets[18])] ??
        CollectionTransferKind.file,
    updatedAt: reader.readDateTime(offsets[19]),
  );
  object.id = id;
  return object;
}

P _collectionTransferJournalRecordDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readStringList(offset) ?? const <String>[]) as P;
    case 1:
      return (reader.readLong(offset)) as P;
    case 2:
      return (reader.readDateTime(offset)) as P;
    case 3:
      return (reader.readStringOrNull(offset)) as P;
    case 4:
      return (reader.readStringOrNull(offset)) as P;
    case 5:
      return (reader.readStringOrNull(offset)) as P;
    case 6:
      return (reader.readString(offset)) as P;
    case 7:
      return (reader.readStringOrNull(offset)) as P;
    case 8:
      return (reader.readString(offset)) as P;
    case 9:
      return (reader.readStringOrNull(offset)) as P;
    case 10:
      return (reader.readString(offset)) as P;
    case 11:
      return (reader.readStringList(offset) ?? []) as P;
    case 12:
      return (reader.readStringOrNull(offset)) as P;
    case 13:
      return (reader.readStringOrNull(offset)) as P;
    case 14:
      return (reader.readStringOrNull(offset)) as P;
    case 15:
      return (reader.readString(offset)) as P;
    case 16:
      return (reader.readStringOrNull(offset)) as P;
    case 17:
      return (_CollectionTransferJournalRecordstatusValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionTransferStatus.prepared) as P;
    case 18:
      return (_CollectionTransferJournalRecordtransferKindValueEnumMap[
              reader.readStringOrNull(offset)] ??
          CollectionTransferKind.file) as P;
    case 19:
      return (reader.readDateTime(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

const _CollectionTransferJournalRecordstatusEnumValueMap = {
  r'prepared': r'prepared',
  r'moved': r'moved',
  r'settled': r'settled',
  r'failed': r'failed',
};
const _CollectionTransferJournalRecordstatusValueEnumMap = {
  r'prepared': CollectionTransferStatus.prepared,
  r'moved': CollectionTransferStatus.moved,
  r'settled': CollectionTransferStatus.settled,
  r'failed': CollectionTransferStatus.failed,
};
const _CollectionTransferJournalRecordtransferKindEnumValueMap = {
  r'file': r'file',
  r'directory': r'directory',
};
const _CollectionTransferJournalRecordtransferKindValueEnumMap = {
  r'file': CollectionTransferKind.file,
  r'directory': CollectionTransferKind.directory,
};

Id _collectionTransferJournalRecordGetId(
    CollectionTransferJournalRecord object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _collectionTransferJournalRecordGetLinks(
    CollectionTransferJournalRecord object) {
  return [];
}

void _collectionTransferJournalRecordAttach(IsarCollection<dynamic> col, Id id,
    CollectionTransferJournalRecord object) {
  object.id = id;
}

extension CollectionTransferJournalRecordByIndex
    on IsarCollection<CollectionTransferJournalRecord> {
  Future<CollectionTransferJournalRecord?> getByOperationId(
      String operationId) {
    return getByIndex(r'operationId', [operationId]);
  }

  CollectionTransferJournalRecord? getByOperationIdSync(String operationId) {
    return getByIndexSync(r'operationId', [operationId]);
  }

  Future<bool> deleteByOperationId(String operationId) {
    return deleteByIndex(r'operationId', [operationId]);
  }

  bool deleteByOperationIdSync(String operationId) {
    return deleteByIndexSync(r'operationId', [operationId]);
  }

  Future<List<CollectionTransferJournalRecord?>> getAllByOperationId(
      List<String> operationIdValues) {
    final values = operationIdValues.map((e) => [e]).toList();
    return getAllByIndex(r'operationId', values);
  }

  List<CollectionTransferJournalRecord?> getAllByOperationIdSync(
      List<String> operationIdValues) {
    final values = operationIdValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'operationId', values);
  }

  Future<int> deleteAllByOperationId(List<String> operationIdValues) {
    final values = operationIdValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'operationId', values);
  }

  int deleteAllByOperationIdSync(List<String> operationIdValues) {
    final values = operationIdValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'operationId', values);
  }

  Future<Id> putByOperationId(CollectionTransferJournalRecord object) {
    return putByIndex(r'operationId', object);
  }

  Id putByOperationIdSync(CollectionTransferJournalRecord object,
      {bool saveLinks = true}) {
    return putByIndexSync(r'operationId', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByOperationId(
      List<CollectionTransferJournalRecord> objects) {
    return putAllByIndex(r'operationId', objects);
  }

  List<Id> putAllByOperationIdSync(
      List<CollectionTransferJournalRecord> objects,
      {bool saveLinks = true}) {
    return putAllByIndexSync(r'operationId', objects, saveLinks: saveLinks);
  }
}

extension CollectionTransferJournalRecordQueryWhereSort on QueryBuilder<
    CollectionTransferJournalRecord, CollectionTransferJournalRecord, QWhere> {
  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhere> anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension CollectionTransferJournalRecordQueryWhere on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QWhereClause> {
  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: id,
        upper: id,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(
        lower: lowerId,
        includeLower: includeLower,
        upper: upperId,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> operationIdEqualTo(String operationId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'operationId',
        value: [operationId],
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> operationIdNotEqualTo(String operationId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'operationId',
              lower: [],
              upper: [operationId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'operationId',
              lower: [operationId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'operationId',
              lower: [operationId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'operationId',
              lower: [],
              upper: [operationId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterWhereClause>
      initiatingProfileIdEqualTo(String initiatingProfileId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'initiatingProfileId',
        value: [initiatingProfileId],
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterWhereClause>
      initiatingProfileIdNotEqualTo(String initiatingProfileId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'initiatingProfileId',
              lower: [],
              upper: [initiatingProfileId],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'initiatingProfileId',
              lower: [initiatingProfileId],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'initiatingProfileId',
              lower: [initiatingProfileId],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'initiatingProfileId',
              lower: [],
              upper: [initiatingProfileId],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> profileIdsElementEqualTo(String profileIdsElement) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'profileIds',
        value: [profileIdsElement],
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterWhereClause> profileIdsElementNotEqualTo(String profileIdsElement) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileIds',
              lower: [],
              upper: [profileIdsElement],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileIds',
              lower: [profileIdsElement],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileIds',
              lower: [profileIdsElement],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'profileIds',
              lower: [],
              upper: [profileIdsElement],
              includeUpper: false,
            ));
      }
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterWhereClause>
      affectedAssetIdsElementEqualTo(String affectedAssetIdsElement) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IndexWhereClause.equalTo(
        indexName: r'affectedAssetIds',
        value: [affectedAssetIdsElement],
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterWhereClause>
      affectedAssetIdsElementNotEqualTo(String affectedAssetIdsElement) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'affectedAssetIds',
              lower: [],
              upper: [affectedAssetIdsElement],
              includeUpper: false,
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'affectedAssetIds',
              lower: [affectedAssetIdsElement],
              includeLower: false,
              upper: [],
            ));
      } else {
        return query
            .addWhereClause(IndexWhereClause.between(
              indexName: r'affectedAssetIds',
              lower: [affectedAssetIdsElement],
              includeLower: false,
              upper: [],
            ))
            .addWhereClause(IndexWhereClause.between(
              indexName: r'affectedAssetIds',
              lower: [],
              upper: [affectedAssetIdsElement],
              includeUpper: false,
            ));
      }
    });
  }
}

extension CollectionTransferJournalRecordQueryFilter on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QFilterCondition> {
  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'affectedAssetIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'affectedAssetIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'affectedAssetIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'affectedAssetIds',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'affectedAssetIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'affectedAssetIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      affectedAssetIdsElementContains(String value,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'affectedAssetIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      affectedAssetIdsElementMatches(String pattern,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'affectedAssetIds',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'affectedAssetIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsElementIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'affectedAssetIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'affectedAssetIds',
        length,
        true,
        length,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'affectedAssetIds',
        0,
        true,
        0,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'affectedAssetIds',
        0,
        false,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsLengthLessThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'affectedAssetIds',
        0,
        true,
        length,
        include,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsLengthGreaterThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'affectedAssetIds',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> affectedAssetIdsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'affectedAssetIds',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> attemptCountEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'attemptCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> attemptCountGreaterThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'attemptCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> attemptCountLessThan(
    int value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'attemptCount',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> attemptCountBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'attemptCount',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> createdAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'createdAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'createdAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'destinationBookmarkData',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'destinationBookmarkData',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'destinationBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'destinationBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'destinationBookmarkData',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'destinationBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'destinationBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationBookmarkDataContains(String value,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'destinationBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationBookmarkDataMatches(String pattern,
          {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'destinationBookmarkData',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationBookmarkData',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationBookmarkDataIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'destinationBookmarkData',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'destinationMediaId',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'destinationMediaId',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'destinationMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'destinationMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'destinationMediaId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'destinationMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'destinationMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationMediaIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'destinationMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationMediaIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'destinationMediaId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationMediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMediaIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'destinationMediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'destinationMetadata',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'destinationMetadata',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'destinationMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'destinationMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'destinationMetadata',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'destinationMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'destinationMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationMetadataContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'destinationMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationMetadataMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'destinationMetadata',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationMetadata',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationMetadataIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'destinationMetadata',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationPath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'destinationPath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'destinationPath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'destinationPath',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'destinationPath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'destinationPath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationPathContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'destinationPath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationPathMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'destinationPath',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationPath',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationPathIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'destinationPath',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'destinationRevision',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'destinationRevision',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'destinationRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'destinationRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'destinationRevision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'destinationRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'destinationRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationRevisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'destinationRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      destinationRevisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'destinationRevision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'destinationRevision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> destinationRevisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'destinationRevision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> idGreaterThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> idLessThan(
    Id value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'id',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'id',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'initiatingProfileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'initiatingProfileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'initiatingProfileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'initiatingProfileId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'initiatingProfileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'initiatingProfileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      initiatingProfileIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'initiatingProfileId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      initiatingProfileIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'initiatingProfileId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'initiatingProfileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> initiatingProfileIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'initiatingProfileId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'lastError',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'lastError',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'lastError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'lastError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'lastError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'lastError',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'lastError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'lastError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      lastErrorContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'lastError',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      lastErrorMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'lastError',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'lastError',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> lastErrorIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'lastError',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'operationId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'operationId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'operationId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'operationId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'operationId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'operationId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      operationIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'operationId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      operationIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'operationId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'operationId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> operationIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'operationId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'profileIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'profileIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'profileIds',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'profileIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'profileIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      profileIdsElementContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'profileIds',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      profileIdsElementMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'profileIds',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'profileIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsElementIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'profileIds',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsLengthEqualTo(int length) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'profileIds',
        length,
        true,
        length,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'profileIds',
        0,
        true,
        0,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'profileIds',
        0,
        false,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsLengthLessThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'profileIds',
        0,
        true,
        length,
        include,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsLengthGreaterThan(
    int length, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'profileIds',
        length,
        include,
        999999,
        true,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> profileIdsLengthBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.listLength(
        r'profileIds',
        lower,
        includeLower,
        upper,
        includeUpper,
      );
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'sourceBookmarkData',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'sourceBookmarkData',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'sourceBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'sourceBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'sourceBookmarkData',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'sourceBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'sourceBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceBookmarkDataContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'sourceBookmarkData',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceBookmarkDataMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'sourceBookmarkData',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceBookmarkData',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceBookmarkDataIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'sourceBookmarkData',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'sourceMediaId',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'sourceMediaId',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'sourceMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'sourceMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'sourceMediaId',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'sourceMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'sourceMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceMediaIdContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'sourceMediaId',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceMediaIdMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'sourceMediaId',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceMediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMediaIdIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'sourceMediaId',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'sourceMetadata',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'sourceMetadata',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'sourceMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'sourceMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'sourceMetadata',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'sourceMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'sourceMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceMetadataContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'sourceMetadata',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceMetadataMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'sourceMetadata',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceMetadata',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceMetadataIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'sourceMetadata',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathEqualTo(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourcePath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'sourcePath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'sourcePath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'sourcePath',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'sourcePath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'sourcePath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourcePathContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'sourcePath',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourcePathMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'sourcePath',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourcePath',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourcePathIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'sourcePath',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionIsNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNull(
        property: r'sourceRevision',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionIsNotNull() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(const FilterCondition.isNotNull(
        property: r'sourceRevision',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionEqualTo(
    String? value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionGreaterThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'sourceRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionLessThan(
    String? value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'sourceRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionBetween(
    String? lower,
    String? upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'sourceRevision',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'sourceRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'sourceRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceRevisionContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'sourceRevision',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      sourceRevisionMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'sourceRevision',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'sourceRevision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> sourceRevisionIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'sourceRevision',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusEqualTo(
    CollectionTransferStatus value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusGreaterThan(
    CollectionTransferStatus value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusLessThan(
    CollectionTransferStatus value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusBetween(
    CollectionTransferStatus lower,
    CollectionTransferStatus upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'status',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      statusContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'status',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      statusMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'status',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'status',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> statusIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'status',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindEqualTo(
    CollectionTransferKind value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'transferKind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindGreaterThan(
    CollectionTransferKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'transferKind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindLessThan(
    CollectionTransferKind value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'transferKind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindBetween(
    CollectionTransferKind lower,
    CollectionTransferKind upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'transferKind',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindStartsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.startsWith(
        property: r'transferKind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindEndsWith(
    String value, {
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.endsWith(
        property: r'transferKind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      transferKindContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.contains(
        property: r'transferKind',
        value: value,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QAfterFilterCondition>
      transferKindMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.matches(
        property: r'transferKind',
        wildcard: pattern,
        caseSensitive: caseSensitive,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'transferKind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> transferKindIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        property: r'transferKind',
        value: '',
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> updatedAtEqualTo(DateTime value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.equalTo(
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> updatedAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.greaterThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> updatedAtLessThan(
    DateTime value, {
    bool include = false,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.lessThan(
        include: include,
        property: r'updatedAt',
        value: value,
      ));
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterFilterCondition> updatedAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(FilterCondition.between(
        property: r'updatedAt',
        lower: lower,
        includeLower: includeLower,
        upper: upper,
        includeUpper: includeUpper,
      ));
    });
  }
}

extension CollectionTransferJournalRecordQueryObject on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QFilterCondition> {}

extension CollectionTransferJournalRecordQueryLinks on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QFilterCondition> {}

extension CollectionTransferJournalRecordQuerySortBy on QueryBuilder<
    CollectionTransferJournalRecord, CollectionTransferJournalRecord, QSortBy> {
  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByAttemptCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'attemptCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByAttemptCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'attemptCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationBookmarkData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationBookmarkData', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationBookmarkDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationBookmarkData', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationMetadata() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMetadata', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationMetadataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMetadata', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationPath', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationPathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationPath', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationRevision', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByDestinationRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationRevision', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByInitiatingProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'initiatingProfileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByInitiatingProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'initiatingProfileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByLastError() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastError', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByLastErrorDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastError', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByOperationId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'operationId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByOperationIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'operationId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceBookmarkData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceBookmarkData', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceBookmarkDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceBookmarkData', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceMetadata() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMetadata', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceMetadataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMetadata', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourcePath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourcePath', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourcePathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourcePath', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceRevision', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortBySourceRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceRevision', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByStatus() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByStatusDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByTransferKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'transferKind', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByTransferKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'transferKind', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> sortByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionTransferJournalRecordQuerySortThenBy on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QSortThenBy> {
  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByAttemptCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'attemptCount', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByAttemptCountDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'attemptCount', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByCreatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'createdAt', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationBookmarkData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationBookmarkData', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationBookmarkDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationBookmarkData', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationMetadata() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMetadata', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationMetadataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationMetadata', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationPath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationPath', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationPathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationPath', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationRevision', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByDestinationRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'destinationRevision', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByInitiatingProfileId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'initiatingProfileId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByInitiatingProfileIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'initiatingProfileId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByLastError() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastError', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByLastErrorDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'lastError', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByOperationId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'operationId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByOperationIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'operationId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceBookmarkData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceBookmarkData', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceBookmarkDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceBookmarkData', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceMediaId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMediaId', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceMediaIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMediaId', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceMetadata() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMetadata', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceMetadataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceMetadata', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourcePath() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourcePath', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourcePathDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourcePath', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceRevision() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceRevision', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenBySourceRevisionDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sourceRevision', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByStatus() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByStatusDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'status', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByTransferKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'transferKind', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByTransferKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'transferKind', Sort.desc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.asc);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QAfterSortBy> thenByUpdatedAtDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'updatedAt', Sort.desc);
    });
  }
}

extension CollectionTransferJournalRecordQueryWhereDistinct on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QDistinct> {
  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByAffectedAssetIds() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'affectedAssetIds');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByAttemptCount() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'attemptCount');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByCreatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'createdAt');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
          QDistinct>
      distinctByDestinationBookmarkData({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'destinationBookmarkData',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByDestinationMediaId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'destinationMediaId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByDestinationMetadata({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'destinationMetadata',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByDestinationPath({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'destinationPath',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByDestinationRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'destinationRevision',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByInitiatingProfileId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'initiatingProfileId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByLastError({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'lastError', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByOperationId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'operationId', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByProfileIds() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'profileIds');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctBySourceBookmarkData({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sourceBookmarkData',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctBySourceMediaId({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sourceMediaId',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctBySourceMetadata({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sourceMetadata',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctBySourcePath({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sourcePath', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctBySourceRevision({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sourceRevision',
          caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByStatus({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'status', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByTransferKind({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'transferKind', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferJournalRecord,
      QDistinct> distinctByUpdatedAt() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'updatedAt');
    });
  }
}

extension CollectionTransferJournalRecordQueryProperty on QueryBuilder<
    CollectionTransferJournalRecord,
    CollectionTransferJournalRecord,
    QQueryProperty> {
  QueryBuilder<CollectionTransferJournalRecord, int, QQueryOperations>
      idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, List<String>, QQueryOperations>
      affectedAssetIdsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'affectedAssetIds');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, int, QQueryOperations>
      attemptCountProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'attemptCount');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, DateTime, QQueryOperations>
      createdAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'createdAt');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      destinationBookmarkDataProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'destinationBookmarkData');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      destinationMediaIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'destinationMediaId');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      destinationMetadataProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'destinationMetadata');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String, QQueryOperations>
      destinationPathProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'destinationPath');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      destinationRevisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'destinationRevision');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String, QQueryOperations>
      initiatingProfileIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'initiatingProfileId');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      lastErrorProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'lastError');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String, QQueryOperations>
      operationIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'operationId');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, List<String>, QQueryOperations>
      profileIdsProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'profileIds');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      sourceBookmarkDataProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sourceBookmarkData');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      sourceMediaIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sourceMediaId');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      sourceMetadataProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sourceMetadata');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String, QQueryOperations>
      sourcePathProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sourcePath');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, String?, QQueryOperations>
      sourceRevisionProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sourceRevision');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferStatus,
      QQueryOperations> statusProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'status');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, CollectionTransferKind,
      QQueryOperations> transferKindProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'transferKind');
    });
  }

  QueryBuilder<CollectionTransferJournalRecord, DateTime, QQueryOperations>
      updatedAtProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'updatedAt');
    });
  }
}
