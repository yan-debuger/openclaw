// Runner-only: make `say` land on channels 1-2 of a multichannel virtual device.
import CoreAudio
import Foundation

let target = CommandLine.arguments[1]
var address = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
var size: UInt32 = 0
AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids)
for id in ids {
    var nameAddress = AudioObjectPropertyAddress(
        mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var name: Unmanaged<CFString>?
    var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name) == noErr,
          let value = name?.takeRetainedValue() as String?, value == target else { continue }
    var stereoAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyPreferredChannelsForStereo, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    var channels: [UInt32] = [0, 0]
    var channelSize = UInt32(MemoryLayout<UInt32>.size * 2)
    let readStatus = AudioObjectGetPropertyData(id, &stereoAddress, 0, nil, &channelSize, &channels)
    print("\(target) preferred stereo before=\(channels) status=\(readStatus)")
    var wanted: [UInt32] = [1, 2]
    let writeStatus = AudioObjectSetPropertyData(id, &stereoAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size * 2), &wanted)
    _ = AudioObjectGetPropertyData(id, &stereoAddress, 0, nil, &channelSize, &channels)
    print("\(target) preferred stereo after=\(channels) status=\(writeStatus)")
}
