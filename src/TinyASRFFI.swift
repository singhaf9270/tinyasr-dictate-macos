import Foundation
import Darwin

/// Dynamic C-ABI loader for native Rust `libtinyasr_bridge.dylib` (wrapping dkaraush/tinyasr).
final class TinyASRFFI {
    typealias VersionFn = @convention(c) () -> UnsafePointer<CChar>?
    typealias EngineLoadFn = @convention(c) (
        UnsafePointer<CChar>,
        UnsafePointer<CChar>,
        UnsafePointer<CChar>?,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> UnsafeMutableRawPointer?
    typealias EngineUnloadFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias StreamCreateFn = @convention(c) (
        UnsafeMutableRawPointer?,
        UnsafePointer<CChar>,
        UnsafePointer<CChar>,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> UnsafeMutableRawPointer?
    typealias StreamAcceptFn = @convention(c) (
        UnsafeMutableRawPointer?,
        UnsafePointer<Float>,
        Int
    ) -> UnsafeMutablePointer<CChar>?
    typealias StreamFinalizeFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutablePointer<CChar>?
    typealias StreamDestroyFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias TranscribePCM32Fn = @convention(c) (
        UnsafeMutableRawPointer?,
        UnsafePointer<Float>,
        Int,
        UnsafePointer<CChar>,
        UnsafePointer<CChar>,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> UnsafeMutablePointer<CChar>?
    typealias StringFreeFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

    let libraryPath: String
    let version: String

    private let dylibHandle: UnsafeMutableRawPointer
    let engineLoad: EngineLoadFn
    let engineUnload: EngineUnloadFn
    let streamCreate: StreamCreateFn
    let streamAcceptPCM32: StreamAcceptFn
    let streamFinalize: StreamFinalizeFn
    let streamDestroy: StreamDestroyFn
    let transcribePCM32: TranscribePCM32Fn
    let stringFree: StringFreeFn

    static func candidateLibraryPaths() -> [String] {
        var paths: [String] = []
        if let fw = Bundle.main.privateFrameworksURL {
            paths.append(fw.appendingPathComponent("libtinyasr_bridge.dylib").path)
        }
        paths.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/libtinyasr_bridge.dylib").path)
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("TinyASRDictate/libtinyasr_bridge.dylib").path
        paths.append(appSupport)
        paths.append("/opt/homebrew/lib/libtinyasr_bridge.dylib")
        paths.append("/usr/local/lib/libtinyasr_bridge.dylib")
        return paths
    }

    init?() {
        var loadedPath: String?
        var handle: UnsafeMutableRawPointer?

        for path in Self.candidateLibraryPaths() {
            if FileManager.default.fileExists(atPath: path),
               let h = dlopen(path, RTLD_NOW | RTLD_LOCAL) {
                loadedPath = path
                handle = h
                break
            }
        }

        guard let finalHandle = handle, let finalPath = loadedPath else {
            return nil
        }

        func loadSym<T>(_ name: String, as type: T.Type) -> T? {
            guard let ptr = dlsym(finalHandle, name) else { return nil }
            return unsafeBitCast(ptr, to: type)
        }

        guard let fLoad = loadSym("tinyasr_engine_load", as: EngineLoadFn.self),
              let fUnload = loadSym("tinyasr_engine_unload", as: EngineUnloadFn.self),
              let fStreamCreate = loadSym("tinyasr_stream_create", as: StreamCreateFn.self),
              let fStreamAccept = loadSym("tinyasr_stream_accept_pcm_f32", as: StreamAcceptFn.self),
              let fStreamFinal = loadSym("tinyasr_stream_finalize", as: StreamFinalizeFn.self),
              let fStreamDestroy = loadSym("tinyasr_stream_destroy", as: StreamDestroyFn.self),
              let fTranscribe = loadSym("tinyasr_transcribe_pcm_f32", as: TranscribePCM32Fn.self),
              let fFree = loadSym("tinyasr_string_free", as: StringFreeFn.self) else {
            dlclose(finalHandle)
            return nil
        }

        let verStr: String
        if let fVer = loadSym("tinyasr_bridge_version", as: VersionFn.self),
           let cstr = fVer() {
            verStr = String(cString: cstr)
        } else {
            verStr = "1.0"
        }

        self.libraryPath = finalPath
        self.version = verStr
        self.dylibHandle = finalHandle
        self.engineLoad = fLoad
        self.engineUnload = fUnload
        self.streamCreate = fStreamCreate
        self.streamAcceptPCM32 = fStreamAccept
        self.streamFinalize = fStreamFinal
        self.streamDestroy = fStreamDestroy
        self.transcribePCM32 = fTranscribe
        self.stringFree = fFree
    }

    deinit {
        dlclose(dylibHandle)
    }

    func consumeCString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr = ptr else { return nil }
        let str = String(cString: ptr)
        stringFree(ptr)
        return str
    }
}
