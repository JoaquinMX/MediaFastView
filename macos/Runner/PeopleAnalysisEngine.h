#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef BOOL (^PeopleAnalysisCancellationCheck)(void);

/// Owns the bundled offline OpenCV face models and the bounded HNSW shards.
@interface PeopleAnalysisEngine : NSObject

- (instancetype)initWithModelDirectory:(NSString *)modelDirectory;

- (NSDictionary<NSString *, id> *)capabilities;

- (nullable NSDictionary<NSString *, id> *)analyzeImageWithArguments:
    (NSDictionary<NSString *, id> *)arguments
    cancellationCheck:(PeopleAnalysisCancellationCheck)cancellationCheck
    error:(NSError * _Nullable * _Nullable)error;

- (nullable NSDictionary<NSString *, id> *)replaceIndexShardWithArguments:
    (NSDictionary<NSString *, id> *)arguments
    error:(NSError * _Nullable * _Nullable)error;

- (nullable NSArray<NSDictionary<NSString *, id> *> *)searchIndexWithArguments:
    (NSDictionary<NSString *, id> *)arguments
    error:(NSError * _Nullable * _Nullable)error;

- (BOOL)removeIndexShardWithArguments:(NSDictionary<NSString *, id> *)arguments
    error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
