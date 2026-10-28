#import "PeopleAnalysisEngine.h"

#import <CommonCrypto/CommonDigest.h>
#import <CoreGraphics/CoreGraphics.h>
#import <FlutterMacOS/FlutterMacOS.h>
#import <ImageIO/ImageIO.h>
#import <opencv2/core.hpp>
#import <opencv2/imgproc.hpp>
#import <opencv2/objdetect/face.hpp>
#import <hnswlib/hnswlib.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <limits>
#include <memory>
#include <queue>
#include <string>
#include <unordered_map>
#include <vector>

namespace {

NSString *const kPeopleErrorDomain = @"MediaFastView.PeopleAnalysis";
NSString *const kPeopleModelVersion =
    @"opencv-4.13.0-yunet-2023mar-sface-2021dec-v1";
NSString *const kPeopleRecipe =
    @"opencv-4.13.0+yunet-2023mar+sface-2021dec+oriented-imageio-2048-v1";
constexpr NSUInteger kDescriptorDimension = 128;
constexpr NSUInteger kMaximumShardEntries = 50000;
constexpr NSUInteger kMaximumQueries = 128;
constexpr NSUInteger kMaximumNeighbors = 50;
constexpr NSUInteger kCandidatesPerShard = 200;
constexpr NSUInteger kIndexFormatVersion = 2;
constexpr size_t kHnswM = 16;
constexpr size_t kEfConstruction = 200;
constexpr size_t kEfSearch = 100;
constexpr size_t kRandomSeed = 271828;
constexpr float kDetectorThreshold = 0.90f;
constexpr float kNmsThreshold = 0.30f;
constexpr int kMinimumGroupingFacePixels = 40;
constexpr int kMaximumWorkingDimension = 2048;

NSError *PeopleError(NSString *code, NSString *message) {
  return [NSError errorWithDomain:kPeopleErrorDomain
                             code:1
                         userInfo:@{
                           NSLocalizedDescriptionKey : message,
                           @"peopleCode" : code,
                         }];
}

void SetPeopleError(NSError **error, NSString *code, NSString *message) {
  if (error != nullptr) {
    *error = PeopleError(code, message);
  }
}

NSString *Sha256(NSData *data) {
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
  NSMutableString *result = [NSMutableString stringWithCapacity:64];
  for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) {
    [result appendFormat:@"%02x", digest[index]];
  }
  return result;
}

NSString *Sha256File(NSString *path) {
  NSData *data = [NSData dataWithContentsOfFile:path
                                        options:NSDataReadingMappedIfSafe
                                          error:nil];
  return data == nil ? nil : Sha256(data);
}

NSString *CanonicalFileRevision(NSString *path, BOOL *isAvailable) {
  if (isAvailable != nullptr) {
    *isAvailable = NO;
  }
  NSURL *canonicalURL = [[[NSURL fileURLWithPath:path]
      URLByResolvingSymlinksInPath] URLByStandardizingPath];
  NSString *canonicalPath = canonicalURL.path;
  if (canonicalURL == nil || !canonicalURL.isFileURL || canonicalPath == nil) {
    return nil;
  }
  NSDictionary<NSFileAttributeKey, id> *attributes =
      [[NSFileManager defaultManager] attributesOfItemAtPath:canonicalPath
                                                       error:nil];
  NSNumber *size = attributes[NSFileSize];
  NSDate *modified = attributes[NSFileModificationDate];
  if (attributes == nil ||
      ![attributes[NSFileType] isEqualToString:NSFileTypeRegular] ||
      size == nil || modified == nil) {
    return nil;
  }
  if (isAvailable != nullptr) {
    *isAvailable = YES;
  }
  const long long modifiedMilliseconds = (long long)std::floor(
      modified.timeIntervalSince1970 * 1000.0);
  return [NSString stringWithFormat:@"%lld_%lld", size.longLongValue,
                                    modifiedMilliseconds];
}

BOOL IsSafeFileComponent(NSString *value) {
  if (value.length == 0 || value.length > 100) {
    return NO;
  }
  NSCharacterSet *allowed =
      [NSCharacterSet characterSetWithCharactersInString:
          @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-."];
  return [value rangeOfCharacterFromSet:allowed.invertedSet].location ==
         NSNotFound;
}

BOOL ReadPackedVectors(id rawData, NSArray *identifiers,
                       std::vector<std::vector<float>> &vectors) {
  if (![rawData isKindOfClass:[FlutterStandardTypedData class]] ||
      ![identifiers isKindOfClass:[NSArray class]]) {
    return NO;
  }
  FlutterStandardTypedData *typedData = (FlutterStandardTypedData *)rawData;
  const NSUInteger vectorCount = identifiers.count;
  const NSUInteger componentCount = vectorCount * kDescriptorDimension;
  if (typedData.type != FlutterStandardDataTypeFloat32 ||
      typedData.elementCount != componentCount ||
      typedData.data.length != componentCount * sizeof(float)) {
    return NO;
  }
  const float *components = (const float *)typedData.data.bytes;
  vectors.clear();
  vectors.resize(vectorCount);
  for (NSUInteger vectorIndex = 0; vectorIndex < vectorCount; vectorIndex++) {
    std::vector<float> &vector = vectors[vectorIndex];
    vector.resize(kDescriptorDimension);
    double squaredNorm = 0.0;
    for (NSUInteger componentIndex = 0; componentIndex < kDescriptorDimension;
         componentIndex++) {
      const float component =
          components[vectorIndex * kDescriptorDimension + componentIndex];
      if (!std::isfinite(component) || std::abs(component) > 1.0e6f) {
        return NO;
      }
      vector[componentIndex] = component;
      squaredNorm += (double)component * component;
    }
    if (!std::isfinite(squaredNorm) || squaredNorm < 1.0e-12) {
      return NO;
    }
    const float inverseNorm = (float)(1.0 / std::sqrt(squaredNorm));
    for (float &component : vector) {
      component *= inverseNorm;
    }
  }
  return YES;
}

double DotProduct(const std::vector<float> &left,
                  const std::vector<float> &right) {
  double result = 0.0;
  for (NSUInteger index = 0; index < kDescriptorDimension; index++) {
    result += (double)left[index] * (double)right[index];
  }
  return std::max(-1.0, std::min(1.0, result));
}

struct IndexEntry {
  std::string faceId;
  std::vector<float> descriptor;
};

struct LoadedShard {
  std::string shardId;
  std::string modelVersion;
  std::string generation;
  std::string contentHash;
  std::vector<IndexEntry> entries;
  std::unique_ptr<hnswlib::InnerProductSpace> space;
  std::unique_ptr<hnswlib::HierarchicalNSW<float>> index;
};

void AppendU16(NSMutableData *data, uint16_t value) {
  const uint8_t bytes[] = {(uint8_t)(value & 0xff),
                           (uint8_t)((value >> 8) & 0xff)};
  [data appendBytes:bytes length:sizeof(bytes)];
}

void AppendU32(NSMutableData *data, uint32_t value) {
  const uint8_t bytes[] = {(uint8_t)(value & 0xff),
                           (uint8_t)((value >> 8) & 0xff),
                           (uint8_t)((value >> 16) & 0xff),
                           (uint8_t)((value >> 24) & 0xff)};
  [data appendBytes:bytes length:sizeof(bytes)];
}

BOOL ReadU16(const uint8_t *bytes, NSUInteger length, NSUInteger &offset,
             uint16_t &value) {
  if (offset + 2 > length) {
    return NO;
  }
  value = (uint16_t)bytes[offset] | ((uint16_t)bytes[offset + 1] << 8);
  offset += 2;
  return YES;
}

BOOL ReadU32(const uint8_t *bytes, NSUInteger length, NSUInteger &offset,
             uint32_t &value) {
  if (offset + 4 > length) {
    return NO;
  }
  value = (uint32_t)bytes[offset] | ((uint32_t)bytes[offset + 1] << 8) |
          ((uint32_t)bytes[offset + 2] << 16) |
          ((uint32_t)bytes[offset + 3] << 24);
  offset += 4;
  return YES;
}

NSData *VectorFileData(const std::vector<IndexEntry> &entries) {
  NSMutableData *data = [NSMutableData data];
  const uint8_t header[] = {'P', 'P', 'L', 'V', '1', 0, 0, 0};
  [data appendBytes:header length:sizeof(header)];
  AppendU32(data, (uint32_t)entries.size());
  for (const IndexEntry &entry : entries) {
    if (entry.faceId.empty() || entry.faceId.size() > UINT16_MAX ||
        entry.descriptor.size() != kDescriptorDimension) {
      return nil;
    }
    AppendU16(data, (uint16_t)entry.faceId.size());
    [data appendBytes:entry.faceId.data() length:entry.faceId.size()];
    [data appendBytes:entry.descriptor.data()
               length:entry.descriptor.size() * sizeof(float)];
  }
  return data;
}

BOOL ParseVectorFile(NSData *data, NSUInteger expectedCount,
                     std::vector<IndexEntry> &entries) {
  if (data.length < 12 || expectedCount > kMaximumShardEntries) {
    return NO;
  }
  const uint8_t *bytes = (const uint8_t *)data.bytes;
  const uint8_t expectedHeader[] = {'P', 'P', 'L', 'V', '1', 0, 0, 0};
  if (std::memcmp(bytes, expectedHeader, sizeof(expectedHeader)) != 0) {
    return NO;
  }
  NSUInteger offset = sizeof(expectedHeader);
  uint32_t count = 0;
  if (!ReadU32(bytes, data.length, offset, count) || count != expectedCount) {
    return NO;
  }
  entries.clear();
  entries.reserve(count);
  std::unordered_map<std::string, bool> seen;
  for (uint32_t item = 0; item < count; item++) {
    uint16_t identifierLength = 0;
    if (!ReadU16(bytes, data.length, offset, identifierLength) ||
        identifierLength == 0 || offset + identifierLength > data.length) {
      return NO;
    }
    std::string identifier((const char *)bytes + offset, identifierLength);
    offset += identifierLength;
    if (seen.find(identifier) != seen.end()) {
      return NO;
    }
    seen.emplace(identifier, true);
    const NSUInteger descriptorBytes =
        kDescriptorDimension * sizeof(float);
    if (offset + descriptorBytes > data.length) {
      return NO;
    }
    IndexEntry entry;
    entry.faceId = std::move(identifier);
    entry.descriptor.resize(kDescriptorDimension);
    std::memcpy(entry.descriptor.data(), bytes + offset, descriptorBytes);
    offset += descriptorBytes;
    double normSquared = 0.0;
    for (float component : entry.descriptor) {
      if (!std::isfinite(component)) {
        return NO;
      }
      normSquared += (double)component * component;
    }
    if (normSquared < 0.98 || normSquared > 1.02) {
      return NO;
    }
    entries.push_back(std::move(entry));
  }
  return offset == data.length;
}

NSString *ShardMetadataPath(NSString *directory, NSString *shardId) {
  return [directory stringByAppendingPathComponent:
      [shardId stringByAppendingString:@".metadata.json"]];
}

NSString *GenerationPath(NSString *directory, NSString *shardId,
                         NSString *generation, NSString *extension) {
  NSString *filename = [NSString stringWithFormat:@"%@.%@.%@", shardId,
                                                  generation, extension];
  return [directory stringByAppendingPathComponent:filename];
}

BOOL SaveIndexFile(const std::vector<IndexEntry> &entries,
                   NSString *temporaryPath, NSString *finalPath,
                   NSError **error) {
  if (entries.empty()) {
    return YES;
  }
  try {
    hnswlib::InnerProductSpace space(kDescriptorDimension);
    hnswlib::HierarchicalNSW<float> index(&space, entries.size(), kHnswM,
                                         kEfConstruction, kRandomSeed);
    for (NSUInteger label = 0; label < entries.size(); label++) {
      index.addPoint(entries[label].descriptor.data(), label);
    }
    index.setEf(kEfSearch);
    index.saveIndex(temporaryPath.UTF8String);
    if (std::rename(temporaryPath.fileSystemRepresentation,
                    finalPath.fileSystemRepresentation) != 0) {
      SetPeopleError(error, @"index_write_failed",
                     @"Could not atomically publish the HNSW shard.");
      return NO;
    }
    return YES;
  } catch (const std::exception &exception) {
    SetPeopleError(error, @"index_build_failed",
                   [NSString stringWithUTF8String:exception.what()]);
    return NO;
  }
}

BOOL ReadShard(NSString *directory, NSString *metadataPath,
               NSString *expectedModelVersion, LoadedShard &shard,
               NSError **error) {
  NSError *readError = nil;
  NSData *metadataData = [NSData dataWithContentsOfFile:metadataPath
                                                options:0
                                                  error:&readError];
  id parsed = metadataData == nil
                  ? nil
                  : [NSJSONSerialization JSONObjectWithData:metadataData
                                                    options:0
                                                      error:&readError];
  if (![parsed isKindOfClass:[NSDictionary class]]) {
    SetPeopleError(error, @"index_corrupt",
                   @"A People shard metadata file is missing or invalid.");
    return NO;
  }
  NSDictionary *metadata = (NSDictionary *)parsed;
  NSString *shardId = metadata[@"shardId"];
  NSString *modelVersion = metadata[@"modelVersion"];
  NSString *generation = metadata[@"generation"];
  NSString *contentHash = metadata[@"contentHash"];
  NSNumber *entryCount = metadata[@"entryCount"];
  NSNumber *formatVersion = metadata[@"formatVersion"];
  NSNumber *descriptorDimension = metadata[@"descriptorDimension"];
  NSNumber *storedM = metadata[@"m"];
  NSNumber *storedEfConstruction = metadata[@"efConstruction"];
  NSNumber *storedEfSearch = metadata[@"efSearch"];
  NSNumber *storedRandomSeed = metadata[@"randomSeed"];
  if (![shardId isKindOfClass:[NSString class]] ||
      !IsSafeFileComponent(shardId) ||
      ![modelVersion isKindOfClass:[NSString class]] ||
      ![generation isKindOfClass:[NSString class]] ||
      !IsSafeFileComponent(generation) ||
      ![contentHash isKindOfClass:[NSString class]] ||
      ![entryCount isKindOfClass:[NSNumber class]] ||
      entryCount.unsignedIntegerValue > kMaximumShardEntries ||
      ![formatVersion isKindOfClass:[NSNumber class]] ||
      formatVersion.unsignedIntegerValue != kIndexFormatVersion ||
      ![descriptorDimension isKindOfClass:[NSNumber class]] ||
      descriptorDimension.unsignedIntegerValue != kDescriptorDimension ||
      ![storedM isKindOfClass:[NSNumber class]] ||
      storedM.unsignedIntegerValue != kHnswM ||
      ![storedEfConstruction isKindOfClass:[NSNumber class]] ||
      storedEfConstruction.unsignedIntegerValue != kEfConstruction ||
      ![storedEfSearch isKindOfClass:[NSNumber class]] ||
      storedEfSearch.unsignedIntegerValue != kEfSearch ||
      ![storedRandomSeed isKindOfClass:[NSNumber class]] ||
      storedRandomSeed.unsignedIntegerValue != kRandomSeed) {
    SetPeopleError(error, @"index_corrupt",
                   @"A People shard metadata record failed validation.");
    return NO;
  }
  if (![modelVersion isEqualToString:expectedModelVersion]) {
    SetPeopleError(error, @"index_corrupt",
                   @"A People shard was created with a different model recipe and must be rebuilt.");
    return NO;
  }

  NSString *vectorPath =
      GenerationPath(directory, shardId, generation, @"vectors");
  NSString *indexPath = GenerationPath(directory, shardId, generation, @"hnsw");
  NSData *vectorData = [NSData dataWithContentsOfFile:vectorPath
                                              options:NSDataReadingMappedIfSafe
                                                error:&readError];
  if (vectorData == nil || ![Sha256(vectorData) isEqualToString:contentHash]) {
    SetPeopleError(error, @"index_corrupt",
                   @"The persisted descriptor sidecar failed its content hash.");
    return NO;
  }

  shard.shardId = shardId.UTF8String ?: "";
  shard.modelVersion = modelVersion.UTF8String ?: "";
  shard.generation = generation.UTF8String ?: "";
  shard.contentHash = contentHash.UTF8String ?: "";
  if (!ParseVectorFile(vectorData, entryCount.unsignedIntegerValue,
                       shard.entries)) {
    SetPeopleError(error, @"index_corrupt",
                   @"The persisted descriptor sidecar failed structural validation.");
    return NO;
  }
  if (shard.entries.empty()) {
    return YES;
  }

  shard.space = std::make_unique<hnswlib::InnerProductSpace>(
      kDescriptorDimension);
  BOOL rebuildIndex = ![[NSFileManager defaultManager]
      fileExistsAtPath:indexPath];
  if (!rebuildIndex) {
    try {
      shard.index = std::make_unique<hnswlib::HierarchicalNSW<float>>(
          shard.space.get(), indexPath.UTF8String, false,
          shard.entries.size());
      shard.index->setEf(kEfSearch);
      rebuildIndex = shard.index->getCurrentElementCount() !=
                     shard.entries.size();
    } catch (const std::exception &) {
      rebuildIndex = YES;
      shard.index.reset();
    }
  }
  if (rebuildIndex) {
    NSString *temporaryIndexPath =
        [indexPath stringByAppendingFormat:@".rebuild-%@",
                                           NSUUID.UUID.UUIDString];
    NSError *buildError = nil;
    if (!SaveIndexFile(shard.entries, temporaryIndexPath, indexPath,
                       &buildError)) {
      if (error != nullptr) {
        *error = buildError;
      }
      return NO;
    }
    shard.index = std::make_unique<hnswlib::HierarchicalNSW<float>>(
        shard.space.get(), indexPath.UTF8String, false,
        shard.entries.size());
    shard.index->setEf(kEfSearch);
  }
  return YES;
}

struct RankedNeighbor {
  std::string faceId;
  double similarity;
};

}  // namespace

class PeopleAnalysisCore {
 public:
  explicit PeopleAnalysisCore(NSString *directory)
      : modelDirectory_(directory.copy) {}

  BOOL modelsExist() const {
    NSFileManager *fileManager = NSFileManager.defaultManager;
    return [fileManager fileExistsAtPath:
                [modelDirectory_ stringByAppendingPathComponent:
                    @"face_detection_yunet_2023mar.onnx"]] &&
           [fileManager fileExistsAtPath:
                [modelDirectory_ stringByAppendingPathComponent:
                    @"face_recognition_sface_2021dec.onnx"]];
  }

  void releaseInferenceModelsForIndexing() {
    // Index maintenance is serialized with image analysis by the Swift handler.
    // Release DNN working memory here; the next photo lazily reloads the pins.
    detector_ = nullptr;
    recognizer_ = nullptr;
  }

  BOOL ensureLoaded(NSError **error) {
    if (detector_ != nullptr && recognizer_ != nullptr) {
      return YES;
    }
    NSString *yunetPath = [modelDirectory_
        stringByAppendingPathComponent:@"face_detection_yunet_2023mar.onnx"];
    NSString *sfacePath = [modelDirectory_
        stringByAppendingPathComponent:@"face_recognition_sface_2021dec.onnx"];
    if (![Sha256File(yunetPath)
            isEqualToString:
                @"8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4"] ||
        ![Sha256File(sfacePath)
            isEqualToString:
                @"0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79"]) {
      SetPeopleError(error, @"models_unavailable",
                     @"Bundled People model files failed SHA-256 validation.");
      return NO;
    }
    try {
      cv::setNumThreads(2);
      detector_ = cv::FaceDetectorYN::create(
          yunetPath.fileSystemRepresentation, "",
          cv::Size(320, 320), kDetectorThreshold, kNmsThreshold, 5000);
      recognizer_ = cv::FaceRecognizerSF::create(
          sfacePath.fileSystemRepresentation, "");
      if (detector_ == nullptr || recognizer_ == nullptr) {
        SetPeopleError(error, @"models_unavailable",
                       @"OpenCV could not load the bundled YuNet and SFace models.");
        return NO;
      }
      return YES;
    } catch (const cv::Exception &exception) {
      SetPeopleError(error, @"models_unavailable",
                     [NSString stringWithUTF8String:exception.what()]);
      return NO;
    }
  }

  NSDictionary *analyze(NSDictionary *arguments,
                        PeopleAnalysisCancellationCheck cancellationCheck,
                        NSError **error) {
    NSString *requestId = arguments[@"requestId"];
    NSString *path = arguments[@"path"];
    if (![requestId isKindOfClass:[NSString class]] || requestId.length == 0 ||
        ![path isKindOfClass:[NSString class]] || path.length == 0) {
      SetPeopleError(error, @"invalid_arguments",
                     @"requestId and path are required for face analysis.");
      return nil;
    }
    NSString *requestedRevision = arguments[@"revision"];
    if (![requestedRevision isKindOfClass:[NSString class]] ||
        requestedRevision.length == 0) {
      SetPeopleError(error, @"invalid_arguments",
                     @"A selected photo revision is required.");
      return nil;
    }
    BOOL sourceAvailable = NO;
    NSString *physicalRevision = CanonicalFileRevision(path, &sourceAvailable);
    if (!sourceAvailable) {
      SetPeopleError(error, @"source_unavailable",
                     @"The selected photo is no longer readable.");
      return nil;
    }
    if (![requestedRevision isEqualToString:physicalRevision]) {
      SetPeopleError(error, @"source_changed",
                     @"The selected photo changed before analysis began.");
      return nil;
    }
    if (cancellationCheck()) {
      SetPeopleError(error, @"cancelled", @"People analysis was cancelled.");
      return nil;
    }
    if (!ensureLoaded(error)) {
      return nil;
    }
    NSURL *url = [NSURL fileURLWithPath:path];
    CGImageSourceRef source = CGImageSourceCreateWithURL(
        (__bridge CFURLRef)url, nullptr);
    if (source == nullptr) {
      SetPeopleError(error, @"decoding_failed",
                     @"ImageIO could not open the selected photo.");
      return nil;
    }
    NSDictionary *thumbnailOptions = @{
      (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
      (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
      (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize :
          @(kMaximumWorkingDimension),
      (__bridge NSString *)kCGImageSourceShouldCacheImmediately : @YES,
    };
    CGImageRef cgImage = CGImageSourceCreateThumbnailAtIndex(
        source, 0, (__bridge CFDictionaryRef)thumbnailOptions);
    CFRelease(source);
    if (cgImage == nullptr) {
      SetPeopleError(error, @"decoding_failed",
                     @"ImageIO could not create an oriented working image.");
      return nil;
    }
    const size_t width = CGImageGetWidth(cgImage);
    const size_t height = CGImageGetHeight(cgImage);
    if (width == 0 || height == 0 || width > kMaximumWorkingDimension ||
        height > kMaximumWorkingDimension) {
      CGImageRelease(cgImage);
      SetPeopleError(error, @"decoding_failed",
                     @"The oriented working image exceeded its size bound.");
      return nil;
    }
    if (cancellationCheck()) {
      CGImageRelease(cgImage);
      SetPeopleError(error, @"cancelled", @"People analysis was cancelled.");
      return nil;
    }

    std::vector<uint8_t> pixels(width * height * 4);
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(
        kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(
        pixels.data(), width, height, 8, width * 4, colorSpace,
        kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    if (context == nullptr) {
      CGImageRelease(cgImage);
      SetPeopleError(error, @"decoding_failed",
                     @"Could not allocate the bounded RGB working image.");
      return nil;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImage);
    CGContextRelease(context);
    CGImageRelease(cgImage);

    cv::Mat rgba((int)height, (int)width, CV_8UC4, pixels.data());
    cv::Mat bgr;
    cv::cvtColor(rgba, bgr, cv::COLOR_RGBA2BGR);
    detector_->setInputSize(bgr.size());
    cv::Mat detections;
    try {
      detector_->detect(bgr, detections);
    } catch (const cv::Exception &exception) {
      SetPeopleError(error, @"inference_failed",
                     [NSString stringWithUTF8String:exception.what()]);
      return nil;
    }
    if (cancellationCheck()) {
      SetPeopleError(error, @"cancelled", @"People analysis was cancelled.");
      return nil;
    }

    NSMutableArray<NSDictionary<NSString *, id> *> *faces =
        [NSMutableArray arrayWithCapacity:(NSUInteger)detections.rows];
    for (int rowIndex = 0; rowIndex < detections.rows; rowIndex++) {
      if (cancellationCheck()) {
        SetPeopleError(error, @"cancelled",
                       @"People analysis was cancelled.");
        return nil;
      }
      const float *row = detections.ptr<float>(rowIndex);
      float x = row[0];
      float y = row[1];
      float faceWidth = row[2];
      float faceHeight = row[3];
      float confidence = row[14];
      if (!std::isfinite(x) || !std::isfinite(y) ||
          !std::isfinite(faceWidth) || !std::isfinite(faceHeight) ||
          !std::isfinite(confidence) || confidence < kDetectorThreshold ||
          faceWidth <= 0 || faceHeight <= 0) {
        continue;
      }
      const float left = std::max(0.0f, std::min((float)width, x));
      const float top = std::max(0.0f, std::min((float)height, y));
      const float right = std::max(0.0f, std::min((float)width, x + faceWidth));
      const float bottom = std::max(0.0f, std::min((float)height, y + faceHeight));
      if (right <= left || bottom <= top) {
        continue;
      }
      const float clippedWidth = right - left;
      const float clippedHeight = bottom - top;
      const float normalizedConfidence =
          std::max(0.0f, std::min(1.0f, confidence));

      NSMutableArray<NSDictionary<NSString *, NSNumber *> *> *landmarks =
          [NSMutableArray arrayWithCapacity:5];
      bool landmarksUsable = true;
      float landmarkValues[10];
      for (int landmark = 0; landmark < 5; landmark++) {
        const float landmarkX = row[4 + landmark * 2];
        const float landmarkY = row[5 + landmark * 2];
        const bool valid = std::isfinite(landmarkX) && std::isfinite(landmarkY) &&
                           landmarkX >= 0 && landmarkY >= 0 &&
                           landmarkX < (float)width && landmarkY < (float)height;
        landmarksUsable = landmarksUsable && valid;
        landmarkValues[landmark * 2] = valid ? landmarkX : 0;
        landmarkValues[landmark * 2 + 1] = valid ? landmarkY : 0;
        [landmarks addObject:@{
          @"x" : @(valid ? landmarkX / (float)width : 0),
          @"y" : @(valid ? landmarkY / (float)height : 0),
        }];
      }
      const float eyeDx = landmarkValues[2] - landmarkValues[0];
      const float eyeDy = landmarkValues[3] - landmarkValues[1];
      const float mouthDx = landmarkValues[8] - landmarkValues[6];
      landmarksUsable = landmarksUsable &&
                        std::hypot(eyeDx, eyeDy) >= 3.0f &&
                        std::abs(mouthDx) >= 3.0f;

      id descriptorValue = NSNull.null;
      if (clippedWidth >= kMinimumGroupingFacePixels &&
          clippedHeight >= kMinimumGroupingFacePixels && landmarksUsable) {
        try {
          cv::Mat faceRow = detections.row(rowIndex);
          cv::Mat aligned;
          cv::Mat features;
          recognizer_->alignCrop(bgr, faceRow, aligned);
          recognizer_->feature(aligned, features);
          cv::Mat descriptor = features.reshape(1, 1);
          descriptor.convertTo(descriptor, CV_32F);
          if (descriptor.total() == kDescriptorDimension) {
            double normSquared = 0.0;
            for (NSUInteger index = 0; index < kDescriptorDimension; index++) {
              const float component = descriptor.at<float>(0, (int)index);
              if (!std::isfinite(component)) {
                normSquared = 0;
                break;
              }
              normSquared += (double)component * component;
            }
            if (normSquared > 1.0e-12 && std::isfinite(normSquared)) {
              const float inverseNorm =
                  (float)(1.0 / std::sqrt(normSquared));
              NSMutableArray<NSNumber *> *descriptorNumbers =
                  [NSMutableArray arrayWithCapacity:kDescriptorDimension];
              for (NSUInteger index = 0; index < kDescriptorDimension; index++) {
                [descriptorNumbers addObject:@(
                    descriptor.at<float>(0, (int)index) * inverseNorm)];
              }
              descriptorValue = descriptorNumbers;
            }
          }
        } catch (const cv::Exception &) {
          descriptorValue = NSNull.null;
        }
      }

      [faces addObject:@{
        @"detectionIndex" : @(rowIndex),
        @"bounds" : @{
          @"left" : @(left / (float)width),
          @"top" : @(top / (float)height),
          @"width" : @(clippedWidth / (float)width),
          @"height" : @(clippedHeight / (float)height),
        },
        @"landmarks" : landmarks,
        @"confidence" : @(normalizedConfidence),
        @"descriptor" : descriptorValue,
      }];
    }

    sourceAvailable = NO;
    physicalRevision = CanonicalFileRevision(path, &sourceAvailable);
    if (!sourceAvailable) {
      SetPeopleError(error, @"source_unavailable",
                     @"The selected photo became unavailable during analysis.");
      return nil;
    }
    if (![requestedRevision isEqualToString:physicalRevision]) {
      SetPeopleError(error, @"source_changed",
                     @"The selected photo changed during analysis.");
      return nil;
    }

    return @{
      @"requestId" : requestId,
      @"assetId" : arguments[@"assetId"] ?: @"",
      @"mediaId" : arguments[@"mediaId"] ?: @"",
      @"revision" : arguments[@"revision"] ?: @"",
      @"sourceWidth" : @((NSInteger)width),
      @"sourceHeight" : @((NSInteger)height),
      @"modelVersion" : kPeopleModelVersion,
      @"recipe" : kPeopleRecipe,
      @"faces" : faces,
    };
  }

 private:
  NSString *modelDirectory_;
  cv::Ptr<cv::FaceDetectorYN> detector_;
  cv::Ptr<cv::FaceRecognizerSF> recognizer_;
};

@implementation PeopleAnalysisEngine {
  std::unique_ptr<PeopleAnalysisCore> _core;
}

- (instancetype)initWithModelDirectory:(NSString *)modelDirectory {
  self = [super init];
  if (self != nil) {
    _core = std::make_unique<PeopleAnalysisCore>(modelDirectory);
  }
  return self;
}

- (NSDictionary<NSString *, id> *)capabilities {
  const BOOL supported = _core != nullptr && _core->modelsExist();
  return @{
    @"supported" : @(supported),
    @"modelVersion" : kPeopleModelVersion,
    @"recipe" : kPeopleRecipe,
    @"unsupportedReason" : supported ? NSNull.null
                                      : @"Bundled YuNet/SFace model files are unavailable.",
    @"opencvVersion" : @"4.13.0",
    @"hnswlibVersion" : @"0.8.0",
  };
}

- (NSDictionary<NSString *, id> *)analyzeImageWithArguments:
    (NSDictionary<NSString *, id> *)arguments
    cancellationCheck:(PeopleAnalysisCancellationCheck)cancellationCheck
    error:(NSError **)error {
  if (_core == nullptr) {
    SetPeopleError(error, @"unsupported", @"The offline People engine is unavailable.");
    return nil;
  }
  try {
    return _core->analyze(arguments, cancellationCheck, error);
  } catch (const cv::Exception &exception) {
    SetPeopleError(error, @"inference_failed",
                   [NSString stringWithUTF8String:exception.what()]);
    return nil;
  } catch (const std::exception &exception) {
    SetPeopleError(error, @"inference_failed",
                   [NSString stringWithUTF8String:exception.what()]);
    return nil;
  }
}

- (NSDictionary<NSString *, id> *)replaceIndexShardWithArguments:
    (NSDictionary<NSString *, id> *)arguments
    error:(NSError **)error {
  NSString *directory = arguments[@"directory"];
  NSString *shardId = arguments[@"shardId"];
  NSString *modelVersion = arguments[@"modelVersion"];
  NSArray *rawEntries = arguments[@"entries"];
  if (![directory isKindOfClass:[NSString class]] ||
      ![shardId isKindOfClass:[NSString class]] || !IsSafeFileComponent(shardId) ||
      ![modelVersion isKindOfClass:[NSString class]] ||
      ![rawEntries isKindOfClass:[NSArray class]] ||
      rawEntries.count > kMaximumShardEntries ||
      ![modelVersion isEqualToString:kPeopleModelVersion]) {
    SetPeopleError(error, @"invalid_arguments",
                   @"A shard requires a safe ID, current model version, and at most 50,000 entries.");
    return nil;
  }
  if (_core != nullptr) {
    _core->releaseInferenceModelsForIndexing();
  }
  NSMutableArray<NSString *> *faceIds =
      [NSMutableArray arrayWithCapacity:rawEntries.count];
  std::vector<IndexEntry> entries;
  entries.reserve(rawEntries.count);
  std::vector<std::vector<float>> descriptors;
  std::unordered_map<std::string, bool> seenIds;
  for (id rawEntry in rawEntries) {
    if (![rawEntry isKindOfClass:[NSDictionary class]]) {
      SetPeopleError(error, @"invalid_arguments", @"A face index entry is invalid.");
      return nil;
    }
    NSDictionary *entry = (NSDictionary *)rawEntry;
    NSString *faceId = entry[@"faceId"];
    if (![faceId isKindOfClass:[NSString class]] || faceId.length == 0 ||
        faceId.length > 1000) {
      SetPeopleError(error, @"invalid_arguments",
                     @"Each face index entry needs a stable nonempty ID.");
      return nil;
    }
    std::string identifier = faceId.UTF8String ?: "";
    if (seenIds.find(identifier) != seenIds.end()) {
      SetPeopleError(error, @"invalid_arguments",
                     @"Face IDs must be unique within an HNSW shard.");
      return nil;
    }
    seenIds.emplace(identifier, true);
    [faceIds addObject:faceId];
  }
  if (!ReadPackedVectors(arguments[@"vectors"], faceIds, descriptors)) {
    SetPeopleError(error, @"invalid_arguments",
                   @"A shard requires a packed Float32 vector for every face ID.");
    return nil;
  }
  for (NSUInteger index = 0; index < faceIds.count; index++) {
    IndexEntry entry;
    entry.faceId = faceIds[index].UTF8String ?: "";
    entry.descriptor = std::move(descriptors[index]);
    entries.push_back(std::move(entry));
  }
  NSFileManager *fileManager = NSFileManager.defaultManager;
  NSError *directoryError = nil;
  if (![fileManager createDirectoryAtPath:directory
              withIntermediateDirectories:YES
                               attributes:nil
                                    error:&directoryError]) {
    if (error != nullptr) {
      *error = directoryError;
    }
    return nil;
  }

  NSString *metadataPath = ShardMetadataPath(directory, shardId);
  NSDictionary *oldMetadata = [NSJSONSerialization
      JSONObjectWithData:[NSData dataWithContentsOfFile:metadataPath] ?: [NSData data]
                 options:0
                   error:nil];
  NSString *oldGeneration = [oldMetadata isKindOfClass:[NSDictionary class]]
                                ? oldMetadata[@"generation"]
                                : nil;
  NSString *generation = NSUUID.UUID.UUIDString.lowercaseString;
  NSString *vectorPath = GenerationPath(directory, shardId, generation, @"vectors");
  NSString *indexPath = GenerationPath(directory, shardId, generation, @"hnsw");
  NSString *temporaryIndexPath = [indexPath stringByAppendingString:@".tmp"];
  NSData *vectorData = VectorFileData(entries);
  if (vectorData == nil ||
      ![vectorData writeToFile:vectorPath options:NSDataWritingAtomic error:error]) {
    if (error == nullptr || *error == nil) {
      SetPeopleError(error, @"index_write_failed",
                     @"Could not write the descriptor sidecar.");
    }
    return nil;
  }
  NSString *contentHash = Sha256(vectorData);
  if (!SaveIndexFile(entries, temporaryIndexPath, indexPath, error)) {
    [fileManager removeItemAtPath:vectorPath error:nil];
    return nil;
  }
  NSDictionary *metadata = @{
    @"formatVersion" : @(kIndexFormatVersion),
    @"descriptorDimension" : @(kDescriptorDimension),
    @"shardId" : shardId,
    @"modelVersion" : modelVersion,
    @"generation" : generation,
    @"entryCount" : @(entries.size()),
    @"contentHash" : contentHash,
    @"m" : @(kHnswM),
    @"efConstruction" : @(kEfConstruction),
    @"efSearch" : @(kEfSearch),
    @"randomSeed" : @(kRandomSeed),
  };
  NSData *metadataData = [NSJSONSerialization dataWithJSONObject:metadata
                                                         options:0
                                                           error:error];
  if (metadataData == nil ||
      ![metadataData writeToFile:metadataPath
                         options:NSDataWritingAtomic
                           error:error]) {
    [fileManager removeItemAtPath:vectorPath error:nil];
    [fileManager removeItemAtPath:indexPath error:nil];
    return nil;
  }
  if ([oldGeneration isKindOfClass:[NSString class]] &&
      IsSafeFileComponent(oldGeneration) &&
      ![oldGeneration isEqualToString:generation]) {
    [fileManager removeItemAtPath:
        GenerationPath(directory, shardId, oldGeneration, @"vectors") error:nil];
    [fileManager removeItemAtPath:
        GenerationPath(directory, shardId, oldGeneration, @"hnsw") error:nil];
  }
  return @{
    @"shardId" : shardId,
    @"modelVersion" : modelVersion,
    @"entryCount" : @(entries.size()),
    @"contentHash" : contentHash,
  };
}

- (NSArray<NSDictionary<NSString *, id> *> *)searchIndexWithArguments:
    (NSDictionary<NSString *, id> *)arguments
    error:(NSError **)error {
  NSString *directory = arguments[@"directory"];
  NSString *modelVersion = arguments[@"modelVersion"];
  NSArray *queryIds = arguments[@"queryIds"];
  NSUInteger limit = [arguments[@"limit"] isKindOfClass:[NSNumber class]]
                         ? [arguments[@"limit"] unsignedIntegerValue]
                         : kMaximumNeighbors;
  if (![directory isKindOfClass:[NSString class]] ||
      ![modelVersion isKindOfClass:[NSString class]] ||
      ![modelVersion isEqualToString:kPeopleModelVersion] ||
      ![queryIds isKindOfClass:[NSArray class]] ||
      queryIds.count > kMaximumQueries || limit == 0 ||
      limit > kMaximumNeighbors) {
    SetPeopleError(error, @"invalid_arguments",
                   @"Search accepts at most 128 queries and 50 neighbors for the current model.");
    return nil;
  }
  NSMutableArray<NSString *> *validatedQueryIds =
      [NSMutableArray arrayWithCapacity:queryIds.count];
  std::vector<std::vector<float>> queries;
  queries.reserve(queryIds.count);
  for (id rawQueryId in queryIds) {
    NSString *queryId = rawQueryId;
    if (![queryId isKindOfClass:[NSString class]] || queryId.length == 0 ||
        queryId.length > 1000) {
      SetPeopleError(error, @"invalid_arguments",
                     @"Each People query needs a stable nonempty ID.");
      return nil;
    }
    [validatedQueryIds addObject:queryId];
  }
  if (!ReadPackedVectors(arguments[@"vectors"], validatedQueryIds, queries)) {
    SetPeopleError(error, @"invalid_arguments",
                   @"Search requires one packed Float32 descriptor for each query ID.");
    return nil;
  }
  std::vector<std::unordered_map<std::string, double>> ranked(queries.size());
  NSError *directoryError = nil;
  if (![NSFileManager.defaultManager fileExistsAtPath:directory]) {
    return @[];
  }
  NSArray<NSString *> *filenames =
      [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory
                                                         error:&directoryError];
  if (filenames == nil) {
    if (directoryError.code == NSFileNoSuchFileError) {
      return @[];
    }
    if (error != nullptr) {
      *error = directoryError;
    }
    return nil;
  }
  for (NSString *filename in filenames) {
    if (![filename hasSuffix:@".metadata.json"]) {
      continue;
    }
    NSString *metadataPath = [directory stringByAppendingPathComponent:filename];
    LoadedShard shard;
    NSError *shardError = nil;
    if (!ReadShard(directory, metadataPath, modelVersion, shard, &shardError)) {
      if (error != nullptr) {
        *error = shardError;
      }
      return nil;
    }
    if (shard.modelVersion != modelVersion.UTF8String || shard.index == nullptr) {
      continue;
    }
    const size_t candidateCount =
        std::min(kCandidatesPerShard, shard.entries.size());
    for (NSUInteger queryIndex = 0; queryIndex < queries.size(); queryIndex++) {
      auto nearest = shard.index->searchKnn(queries[queryIndex].data(),
                                           candidateCount);
      while (!nearest.empty()) {
        const auto candidate = nearest.top();
        nearest.pop();
        const size_t label = (size_t)candidate.second;
        if (label >= shard.entries.size()) {
          continue;
        }
        const IndexEntry &entry = shard.entries[label];
        const double similarity =
            DotProduct(queries[queryIndex], entry.descriptor);
        auto &perQuery = ranked[queryIndex];
        auto previous = perQuery.find(entry.faceId);
        if (previous != perQuery.end()) {
          if (previous->second < similarity) {
            previous->second = similarity;
          }
        } else if (perQuery.size() < limit) {
          perQuery[entry.faceId] = similarity;
        } else {
          auto worst = perQuery.begin();
          for (auto candidateInTopSet = std::next(perQuery.begin());
               candidateInTopSet != perQuery.end(); ++candidateInTopSet) {
            if (candidateInTopSet->second < worst->second ||
                (candidateInTopSet->second == worst->second &&
                 candidateInTopSet->first > worst->first)) {
              worst = candidateInTopSet;
            }
          }
          if (similarity > worst->second ||
              (similarity == worst->second && entry.faceId < worst->first)) {
            perQuery.erase(worst);
            perQuery[entry.faceId] = similarity;
          }
        }
      }
    }
    // The shard, its vectors and its graph are released before the next shard.
  }

  NSMutableArray<NSDictionary<NSString *, id> *> *neighbors =
      [NSMutableArray array];
  for (NSUInteger queryIndex = 0; queryIndex < ranked.size(); queryIndex++) {
    std::vector<RankedNeighbor> sorted;
    sorted.reserve(ranked[queryIndex].size());
    for (const auto &candidate : ranked[queryIndex]) {
      sorted.push_back({candidate.first, candidate.second});
    }
    std::sort(sorted.begin(), sorted.end(),
              [](const RankedNeighbor &left, const RankedNeighbor &right) {
                if (left.similarity != right.similarity) {
                  return left.similarity > right.similarity;
                }
                return left.faceId < right.faceId;
              });
    const NSUInteger count = std::min(limit, sorted.size());
    for (NSUInteger index = 0; index < count; index++) {
      NSString *faceId = [NSString stringWithUTF8String:sorted[index].faceId.c_str()];
      [neighbors addObject:@{
        @"queryId" : validatedQueryIds[queryIndex],
        @"faceId" : faceId ?: @"",
        @"cosineSimilarity" : @(sorted[index].similarity),
      }];
    }
  }
  return neighbors;
}

- (BOOL)removeIndexShardWithArguments:(NSDictionary<NSString *, id> *)arguments
    error:(NSError **)error {
  NSString *directory = arguments[@"directory"];
  NSString *shardId = arguments[@"shardId"];
  if (![directory isKindOfClass:[NSString class]] ||
      ![shardId isKindOfClass:[NSString class]] || !IsSafeFileComponent(shardId)) {
    SetPeopleError(error, @"invalid_arguments",
                   @"A shard removal requires a safe shard ID and directory.");
    return NO;
  }
  NSFileManager *fileManager = NSFileManager.defaultManager;
  NSString *metadataPath = ShardMetadataPath(directory, shardId);
  NSDictionary *metadata = [NSJSONSerialization
      JSONObjectWithData:[NSData dataWithContentsOfFile:metadataPath] ?: [NSData data]
                 options:0
                   error:nil];
  NSString *generation = [metadata isKindOfClass:[NSDictionary class]]
                             ? metadata[@"generation"]
                             : nil;
  NSError *removeError = nil;
  if ([fileManager fileExistsAtPath:metadataPath] &&
      ![fileManager removeItemAtPath:metadataPath error:&removeError]) {
    if (error != nullptr) {
      *error = removeError;
    }
    return NO;
  }
  if ([generation isKindOfClass:[NSString class]] && IsSafeFileComponent(generation)) {
    [fileManager removeItemAtPath:
        GenerationPath(directory, shardId, generation, @"vectors") error:nil];
    [fileManager removeItemAtPath:
        GenerationPath(directory, shardId, generation, @"hnsw") error:nil];
  }
  return YES;
}

@end
