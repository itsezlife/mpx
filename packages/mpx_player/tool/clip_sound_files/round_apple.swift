// Writes a round video as the recorder of mpx_capture does on iOS and macOS,
// of a grey picture and a made-up tone: silence for a second, then 1 kHz.
//
//   swift round_apple.swift <output.mp4>
import AVFoundation

let rate = 48_000
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.removeItem(at: output)
let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
let video = AVAssetWriterInput(
  mediaType: .video,
  outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000],
  ])
let pictures = AVAssetWriterInputPixelBufferAdaptor(
  assetWriterInput: video, sourcePixelBufferAttributes: nil)
var layout = AudioChannelLayout()
layout.mChannelLayoutTag = kAudioChannelLayoutTag_Mono
let audio = AVAssetWriterInput(
  mediaType: .audio,
  outputSettings: [
    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Double(rate),
    AVNumberOfChannelsKey: 1,
    AVChannelLayoutKey: Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size),
    AVEncoderBitRateKey: 64_000,
  ])
writer.add(video)
writer.add(audio)
guard writer.startWriting() else { throw writer.error! }
// A camera's clock does not begin at 0.
let start = CMTime(value: 1_234_567, timescale: 1000)
writer.startSession(atSourceTime: start)

var shape = AudioStreamBasicDescription(
  mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
  mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
  mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
  mBitsPerChannel: 16, mReserved: 0)
var format: CMAudioFormatDescription!
CMAudioFormatDescriptionCreate(
  allocator: nil, asbd: &shape, layoutSize: 0, layout: nil, magicCookieSize: 0,
  magicCookie: nil, extensions: nil, formatDescriptionOut: &format)

func picture(_ index: Int) {
  var buffer: CVPixelBuffer!
  CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
  CVPixelBufferLockBaseAddress(buffer, [])
  memset(CVPixelBufferGetBaseAddress(buffer)!, 128, CVPixelBufferGetDataSize(buffer))
  CVPixelBufferUnlockBaseAddress(buffer, [])
  pictures.append(
    buffer, withPresentationTime: start + CMTime(value: Int64(index), timescale: 10))
}

func sound(_ from: Int, _ count: Int) {
  let samples = (from..<from + count).map { at -> Int16 in
    at < rate ? 0 : Int16(0.5 * 32767 * sin(2 * Double.pi * 1000 * Double(at) / Double(rate)))
  }
  var block: CMBlockBuffer!
  CMBlockBufferCreateWithMemoryBlock(
    allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil,
    customBlockSource: nil, offsetToData: 0, dataLength: count * 2,
    flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
  CMBlockBufferReplaceDataBytes(
    with: samples, blockBuffer: block, offsetIntoDestination: 0, dataLength: count * 2)
  var buffer: CMSampleBuffer!
  CMAudioSampleBufferCreateReadyWithPacketDescriptions(
    allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: count,
    presentationTimeStamp: start + CMTime(value: Int64(from), timescale: Int32(rate)),
    packetDescriptions: nil, sampleBufferOut: &buffer)
  audio.append(buffer)
}

// The writer may want more of one before it takes the other.
let count = 30
var shown = 0
var heard = 0
while shown < count || heard < count {
  if shown < count && video.isReadyForMoreMediaData {
    picture(shown)
    shown += 1
    if shown == count { video.markAsFinished() }
  } else if heard < count && audio.isReadyForMoreMediaData {
    sound(heard * rate / 10, rate / 10)
    heard += 1
    if heard == count { audio.markAsFinished() }
  } else {
    usleep(1000)
  }
}
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
if let error = writer.error { throw error }
