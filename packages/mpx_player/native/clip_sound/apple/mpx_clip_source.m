// The side of iOS and macOS: an AVAssetReader over the sound track alone.

#import <AVFoundation/AVFoundation.h>

#include <stdlib.h>

#include "mpx_clip_source.h"

@interface MpxClipSource : NSObject
@property(nonatomic) AVAssetReader* reader;
@property(nonatomic) AVAssetReaderTrackOutput* output;
@property(nonatomic) NSMutableData* samples;
@end

@implementation MpxClipSource
@end

int32_t mpx_clip_source_is_available(void) { return 1; }

static int32_t number_of(NSError* error) { return (int32_t)error.code; }

// Waits for the asset's tracks: what asks for them without waiting is the same
// work on the calling thread, and deprecated.
static NSError* load(AVURLAsset* asset) {
  NSArray<NSString*>* keys = @[ @"tracks", @"duration" ];
  dispatch_semaphore_t loaded = dispatch_semaphore_create(0);
  [asset loadValuesAsynchronouslyForKeys:keys
                       completionHandler:^{
                         dispatch_semaphore_signal(loaded);
                       }];
  dispatch_semaphore_wait(loaded, DISPATCH_TIME_FOREVER);
  for (NSString* key in keys) {
    NSError* error = nil;
    if ([asset statusOfValueForKey:key error:&error] != AVKeyValueStatusLoaded) {
      return error ?: [NSError errorWithDomain:AVFoundationErrorDomain
                                          code:AVErrorUnknown
                                      userInfo:nil];
    }
  }
  return nil;
}

static mpx_clip_source* refuse(mpx_clip_sound_info* info, int32_t error,
                               NSError* cause) {
  info->error = error;
  info->detail = number_of(cause);
  return NULL;
}

mpx_clip_source* mpx_clip_source_open(const char* path, const char* mime_type,
                                      mpx_clip_sound_info* info) {
  // The caller names the file so that its name says what it is.
  (void)mime_type;
  @autoreleasepool {
    NSString* name = [NSString stringWithUTF8String:path];
    if (!name) return refuse(info, MPX_CLIP_SOUND_UNREADABLE, nil);
    AVURLAsset* asset =
        [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:name]
                            options:@{
                              AVURLAssetPreferPreciseDurationAndTimingKey : @YES
                            }];
    NSError* error = load(asset);
    if (error) return refuse(info, MPX_CLIP_SOUND_UNREADABLE, error);
    AVAssetTrack* track =
        [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (!track) return refuse(info, MPX_CLIP_SOUND_NO_SOUND, nil);
    if (!track.isDecodable) return refuse(info, MPX_CLIP_SOUND_UNSUPPORTED, nil);

    AVAssetReader* reader = [AVAssetReader assetReaderWithAsset:asset
                                                          error:&error];
    if (!reader) return refuse(info, MPX_CLIP_SOUND_UNREADABLE, error);
    // Neither a rate nor channels: they stay the file's.
    AVAssetReaderTrackOutput* output = [AVAssetReaderTrackOutput
        assetReaderTrackOutputWithTrack:track
                         outputSettings:@{
                           AVFormatIDKey : @(kAudioFormatLinearPCM),
                           AVLinearPCMBitDepthKey : @32,
                           AVLinearPCMIsFloatKey : @YES,
                           AVLinearPCMIsBigEndianKey : @NO,
                           AVLinearPCMIsNonInterleaved : @NO,
                         }];
    output.alwaysCopiesSampleData = NO;
    if (![reader canAddOutput:output]) {
      return refuse(info, MPX_CLIP_SOUND_UNSUPPORTED, reader.error);
    }
    [reader addOutput:output];
    if (![reader startReading]) {
      return refuse(info, MPX_CLIP_SOUND_UNREADABLE, reader.error);
    }

    const CMFormatDescriptionRef format =
        (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
    const AudioStreamBasicDescription* shape =
        format ? CMAudioFormatDescriptionGetStreamBasicDescription(format)
               : NULL;
    if (shape) {
      info->sample_rate = (int32_t)shape->mSampleRate;
      info->channels = (int32_t)shape->mChannelsPerFrame;
    }
    const CMTime length = CMTimeConvertScale(
        track.timeRange.duration, 1000000, kCMTimeRoundingMethod_RoundHalfAwayFromZero);
    if (CMTIME_IS_NUMERIC(length) && length.value > 0) {
      const CMTime start = CMTimeConvertScale(
          track.timeRange.start, 1000000, kCMTimeRoundingMethod_RoundHalfAwayFromZero);
      info->duration =
          length.value + (CMTIME_IS_NUMERIC(start) ? start.value : 0);
    }

    MpxClipSource* source = [MpxClipSource new];
    source.reader = reader;
    source.output = output;
    source.samples = [NSMutableData data];
    return (mpx_clip_source*)CFBridgingRetain(source);
  }
}

int32_t mpx_clip_source_next(mpx_clip_source* handle, mpx_clip_piece* piece,
                             int32_t* detail) {
  @autoreleasepool {
    MpxClipSource* source = (__bridge MpxClipSource*)handle;
    while (true) {
      const CMSampleBufferRef buffer = [source.output copyNextSampleBuffer];
      if (!buffer) {
        if (source.reader.status == AVAssetReaderStatusCompleted) return 0;
        *detail = number_of(source.reader.error);
        return MPX_CLIP_SOUND_UNREADABLE;
      }
      const CMBlockBufferRef data = CMSampleBufferGetDataBuffer(buffer);
      const CMFormatDescriptionRef format =
          CMSampleBufferGetFormatDescription(buffer);
      const AudioStreamBasicDescription* shape =
          format ? CMAudioFormatDescriptionGetStreamBasicDescription(format)
                 : NULL;
      const size_t bytes = data ? CMBlockBufferGetDataLength(data) : 0;
      // A buffer may be only a mark in the stream.
      if (!shape || shape->mBytesPerFrame == 0 || bytes < shape->mBytesPerFrame) {
        CFRelease(buffer);
        continue;
      }
      source.samples.length = bytes;
      const OSStatus status =
          CMBlockBufferCopyDataBytes(data, 0, bytes, source.samples.mutableBytes);
      const CMTime time = CMTimeConvertScale(
          CMSampleBufferGetOutputPresentationTimeStamp(buffer), 1000000,
          kCMTimeRoundingMethod_RoundHalfAwayFromZero);
      piece->samples = (const float*)source.samples.bytes;
      piece->count = (int64_t)(bytes / shape->mBytesPerFrame);
      piece->time = CMTIME_IS_NUMERIC(time) ? time.value : 0;
      piece->sample_rate = (int32_t)shape->mSampleRate;
      piece->channels = (int32_t)shape->mChannelsPerFrame;
      CFRelease(buffer);
      if (status != kCMBlockBufferNoErr) {
        *detail = status;
        return MPX_CLIP_SOUND_UNREADABLE;
      }
      return 1;
    }
  }
}

int32_t mpx_clip_source_is_trimmed(const mpx_clip_source* handle) {
  (void)handle;
  return 1;
}

void mpx_clip_source_close(mpx_clip_source* handle) {
  @autoreleasepool {
    MpxClipSource* source = (MpxClipSource*)CFBridgingRelease(handle);
    [source.reader cancelReading];
  }
}
