#import <FlutterMacOS/FlutterMacOS.h>
#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <sys/sysctl.h>

#import "PeopleAnalysisEngine.h"

#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <thread>
#include <unordered_set>
#include <vector>

namespace {

constexpr size_t kDimension = 128;
constexpr size_t kEntriesPerShard = 50000;
constexpr size_t kShardCount = 4;
constexpr size_t kQueryCount = 128;
constexpr size_t kNeighbors = 50;
constexpr uint64_t kMaximumAdditionalFootprint = 512ULL * 1024ULL * 1024ULL;
NSString *const kModelVersion =
    @"opencv-4.13.0-yunet-2023mar-sface-2021dec-v1";

using Descriptor = std::array<float, kDimension>;

Descriptor MakeDescriptor(uint64_t seed) {
  Descriptor descriptor{};
  uint64_t state = seed;
  double squaredNorm = 0.0;
  for (float &component : descriptor) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    component = static_cast<float>(state & 0xffffULL) / 32767.5f - 1.0f;
    squaredNorm += static_cast<double>(component) * component;
  }
  const float inverseNorm = static_cast<float>(1.0 / std::sqrt(squaredNorm));
  for (float &component : descriptor) {
    component *= inverseNorm;
  }
  return descriptor;
}

NSData *PackDescriptors(const std::vector<Descriptor> &descriptors) {
  NSMutableData *data = [NSMutableData dataWithLength:
      descriptors.size() * kDimension * sizeof(float)];
  float *destination = static_cast<float *>(data.mutableBytes);
  for (size_t index = 0; index < descriptors.size(); index++) {
    std::memcpy(destination + index * kDimension,
                descriptors[index].data(), kDimension * sizeof(float));
  }
  return data;
}

uint64_t PhysicalFootprintBytes() {
  task_vm_info_data_t info{};
  mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
  const kern_return_t result = task_info(
      mach_task_self(), TASK_VM_INFO, reinterpret_cast<task_info_t>(&info),
      &count);
  return result == KERN_SUCCESS ? info.phys_footprint : 0;
}

NSString *MachineModel() {
  size_t size = 0;
  if (sysctlbyname("hw.model", nullptr, &size, nullptr, 0) != 0 || size == 0) {
    return @"unknown";
  }
  std::vector<char> value(size, '\0');
  if (sysctlbyname("hw.model", value.data(), &size, nullptr, 0) != 0) {
    return @"unknown";
  }
  return [NSString stringWithUTF8String:value.data()] ?: @"unknown";
}

NSString *Architecture() {
#if defined(__arm64__) || defined(__aarch64__)
  return @"arm64";
#elif defined(__x86_64__)
  return @"x86_64";
#else
  return @"unknown";
#endif
}

int Fail(NSString *message) {
  std::fprintf(stderr, "PEOPLE_INDEX_BENCHMARK failed: %s\n",
               message.UTF8String ?: "unknown error");
  return 1;
}

}  // namespace

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    if (argc != 4) {
      return Fail(@"usage: people_index_benchmark <bundled-model-directory> <redistributable-fixture> <index-only|combined>");
    }
    NSString *modelDirectory = [NSString stringWithUTF8String:argv[1]];
    NSString *mode = [NSString stringWithUTF8String:argv[3]];
    const bool combinedMode = [mode isEqualToString:@"combined"];
    if (!combinedMode && ![mode isEqualToString:@"index-only"]) {
      return Fail(@"benchmark mode must be index-only or combined");
    }
    PeopleAnalysisEngine *engine =
        [[PeopleAnalysisEngine alloc] initWithModelDirectory:modelDirectory];
    NSDictionary *capabilities = engine.capabilities;
    if (![capabilities[@"supported"] boolValue] ||
        ![capabilities[@"modelVersion"] isEqualToString:kModelVersion]) {
      return Fail(@"the pinned offline People engine is unavailable");
    }

    std::vector<Descriptor> queries;
    queries.reserve(kQueryCount);
    NSMutableArray<NSString *> *queryIds =
        [NSMutableArray arrayWithCapacity:kQueryCount];
    for (size_t index = 0; index < kQueryCount; index++) {
      queries.push_back(MakeDescriptor(0x51A70000ULL + index));
      [queryIds addObject:[NSString stringWithFormat:@"query-%zu", index]];
    }

    const uint64_t baseline = PhysicalFootprintBytes();
    std::atomic<bool> sampling{true};
    std::atomic<uint64_t> sampledPeak{baseline};
    std::thread sampler([&] {
      while (sampling.load(std::memory_order_relaxed)) {
        const uint64_t current = PhysicalFootprintBytes();
        uint64_t previous = sampledPeak.load(std::memory_order_relaxed);
        while (current > previous &&
               !sampledPeak.compare_exchange_weak(
                   previous, current, std::memory_order_relaxed)) {
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(2));
      }
    });

    NSUInteger fixtureFaceCount = 0;
    if (combinedMode) {
      NSDictionary *fixtureResult = nil;
      @autoreleasepool {
        fixtureResult = [engine
            analyzeImageWithArguments:@{
              @"requestId" : @"combined-memory-fixture",
              @"assetId" : @"licensed-fixture",
              @"mediaId" : @"licensed-fixture",
              @"revision" : @"1",
              @"path" : [NSString stringWithUTF8String:argv[2]],
            }
                        cancellationCheck:^BOOL {
                          return NO;
                        }
                                         error:nil];
      }
      if (fixtureResult == nil ||
          [fixtureResult[@"faces"] count] == 0) {
        sampling.store(false, std::memory_order_relaxed);
        sampler.join();
        return Fail(@"the pinned offline models failed the licensed photo preflight");
      }
      fixtureFaceCount = [fixtureResult[@"faces"] count];
      fixtureResult = nil;
    }
    const uint64_t afterInference = PhysicalFootprintBytes();
    if (combinedMode) {
      std::fprintf(stderr,
                   "PEOPLE_MODEL_PREFLIGHT faces=%lu physical_footprint_bytes=%llu\n",
                   static_cast<unsigned long>(fixtureFaceCount),
                   static_cast<unsigned long long>(afterInference));
    }

    NSString *indexDirectory = [NSTemporaryDirectory()
        stringByAppendingPathComponent:
            [NSString stringWithFormat:@"people-index-benchmark-%@",
                                       NSUUID.UUID.UUIDString]];
    const auto buildStart = std::chrono::steady_clock::now();
    for (size_t shard = 0; shard < kShardCount; shard++) {
      const auto shardStart = std::chrono::steady_clock::now();
      bool shardSucceeded = false;
      @autoreleasepool {
        NSMutableArray<NSDictionary<NSString *, NSString *> *> *entries =
            [NSMutableArray arrayWithCapacity:kEntriesPerShard];
        std::vector<Descriptor> descriptors;
        descriptors.reserve(kEntriesPerShard);
        for (size_t entry = 0; entry < kEntriesPerShard; entry++) {
          [entries addObject:@{
            @"faceId" : [NSString stringWithFormat:@"face-%zu-%zu", shard,
                                                    entry],
          }];
          if (entry < kQueryCount) {
            descriptors.push_back(queries[entry]);
          } else {
            const uint64_t seed =
                shard * kEntriesPerShard + entry + 0x200000ULL;
            descriptors.push_back(MakeDescriptor(seed));
          }
        }
        NSDictionary *arguments = @{
              @"directory" : indexDirectory,
              @"shardId" : [NSString stringWithFormat:@"shard_%zu", shard],
              @"modelVersion" : kModelVersion,
              @"entries" : entries,
              @"vectors" : [FlutterStandardTypedData
                                typedDataWithFloat32:PackDescriptors(descriptors)],
            };
        FlutterStandardMethodCodec *codec =
            FlutterStandardMethodCodec.sharedInstance;
        FlutterMethodCall *call = [FlutterMethodCall
            methodCallWithMethodName:@"replaceIndexShard"
                           arguments:arguments];
        NSData *message = [codec encodeMethodCall:call];
        FlutterMethodCall *decodedCall = [codec decodeMethodCall:message];
        message = nil;
        NSDictionary *metadata = [engine
            replaceIndexShardWithArguments:decodedCall.arguments
                                     error:nil];
        shardSucceeded = metadata != nil &&
            [metadata[@"entryCount"] unsignedIntegerValue] == kEntriesPerShard;
      }
      if (!shardSucceeded) {
        sampling.store(false, std::memory_order_relaxed);
        sampler.join();
        [[NSFileManager defaultManager] removeItemAtPath:indexDirectory error:nil];
        return Fail([NSString stringWithFormat:@"shard %zu failed to build",
                                               shard]);
      }
      const double seconds = std::chrono::duration<double>(
          std::chrono::steady_clock::now() - shardStart)
                                 .count();
      std::fprintf(stderr,
                   "PEOPLE_INDEX_BUILD mode=%s shard=%zu entries=%zu elapsed_s=%.3f footprint_bytes=%llu\n",
                   mode.UTF8String, shard, kEntriesPerShard, seconds,
                   static_cast<unsigned long long>(PhysicalFootprintBytes()));
    }
    const double buildSeconds = std::chrono::duration<double>(
        std::chrono::steady_clock::now() - buildStart)
                                    .count();

    const auto searchStart = std::chrono::steady_clock::now();
    NSArray<NSDictionary<NSString *, id> *> *neighbors = nil;
    @autoreleasepool {
      neighbors = [engine
          searchIndexWithArguments:@{
            @"directory" : indexDirectory,
            @"modelVersion" : kModelVersion,
            @"queryIds" : queryIds,
            @"vectors" : [FlutterStandardTypedData
                              typedDataWithFloat32:PackDescriptors(queries)],
            @"limit" : @(kNeighbors),
          }
                                   error:nil];
    }
    const double searchSeconds = std::chrono::duration<double>(
        std::chrono::steady_clock::now() - searchStart)
                                     .count();
    if (neighbors.count != kQueryCount * kNeighbors) {
      sampling.store(false, std::memory_order_relaxed);
      sampler.join();
      [[NSFileManager defaultManager] removeItemAtPath:indexDirectory error:nil];
      return Fail([NSString stringWithFormat:
                        @"expected %zu results, received %lu",
                        kQueryCount * kNeighbors,
                        static_cast<unsigned long>(neighbors.count)]);
    }
    size_t exactAnchorMatches = 0;
    for (size_t query = 0; query < kQueryCount; query++) {
      NSString *queryId = queryIds[query];
      NSMutableArray<NSDictionary<NSString *, id> *> *forQuery =
          [NSMutableArray arrayWithCapacity:kNeighbors];
      for (NSDictionary<NSString *, id> *neighbor in neighbors) {
        if ([neighbor[@"queryId"] isEqual:queryId]) {
          [forQuery addObject:neighbor];
        }
      }
      if (forQuery.count != kNeighbors) {
        sampling.store(false, std::memory_order_relaxed);
        sampler.join();
        [[NSFileManager defaultManager] removeItemAtPath:indexDirectory error:nil];
        return Fail([NSString stringWithFormat:@"query %@ did not return top 50",
                                               queryId]);
      }
      NSMutableSet<NSString *> *uniqueNeighbors =
          [NSMutableSet setWithCapacity:kNeighbors];
      double previousSimilarity = std::numeric_limits<double>::infinity();
      for (NSDictionary<NSString *, id> *neighbor in forQuery) {
        NSString *faceId = neighbor[@"faceId"];
        NSNumber *similarity = neighbor[@"cosineSimilarity"];
        if (![faceId isKindOfClass:[NSString class]] ||
            ![similarity isKindOfClass:[NSNumber class]] ||
            similarity.doubleValue > previousSimilarity + 1.0e-9 ||
            similarity.doubleValue < -1.000001 ||
            similarity.doubleValue > 1.000001 ||
            [uniqueNeighbors containsObject:faceId]) {
          sampling.store(false, std::memory_order_relaxed);
          sampler.join();
          [[NSFileManager defaultManager] removeItemAtPath:indexDirectory error:nil];
          return Fail([NSString stringWithFormat:
                            @"query %@ returned invalid/unsorted global neighbors",
                            queryId]);
        }
        previousSimilarity = similarity.doubleValue;
        [uniqueNeighbors addObject:faceId];
      }
      for (size_t shard = 0; shard < kShardCount; shard++) {
        NSString *anchorId = [NSString stringWithFormat:@"face-%zu-%zu", shard,
                                                        query];
        if ([uniqueNeighbors containsObject:anchorId]) {
          exactAnchorMatches++;
        }
      }
    }

    sampling.store(false, std::memory_order_relaxed);
    sampler.join();
    const uint64_t peak = sampledPeak.load(std::memory_order_relaxed);
    const uint64_t additional = peak > baseline ? peak - baseline : 0;
    const double additionalMiB = static_cast<double>(additional) / 1048576.0;
    NSLog(@"PEOPLE_INDEX_BENCHMARK mode=%@ machine=%@ architecture=%@ "
          @"faces=200000 shards=4 shard_limit=50000 queries=128 neighbors=50 "
          @"M=16 efConstruction=200 efSearch=100 seed=271828 "
          @"exact_anchor_recall=%zu/512 "
          @"model_faces=%lu post_inference_footprint_bytes=%llu "
          @"build_s=%.3f search_s=%.3f baseline_footprint_bytes=%llu "
          @"sampled_peak_bytes=%llu additional_peak_mib=%.1f",
          mode, MachineModel(), Architecture(), exactAnchorMatches,
          static_cast<unsigned long>(fixtureFaceCount),
          static_cast<unsigned long long>(afterInference), buildSeconds,
          searchSeconds,
          static_cast<unsigned long long>(baseline),
          static_cast<unsigned long long>(peak), additionalMiB);
    [[NSFileManager defaultManager] removeItemAtPath:indexDirectory error:nil];
    return additional <= kMaximumAdditionalFootprint
               ? 0
               : Fail(@"the 200k-face index exceeded the 512 MiB footprint budget");
  }
}
