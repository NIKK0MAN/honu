import CoreVideo
import Flutter
import Mpv
import OpenGLES
import UIKit

/// mpv's picture as a Flutter texture: OpenGL on an iPhone, drawn by the
/// processor in the simulator (whose OpenGL can't share pictures). After
/// media_kit's TextureHW and TextureSW (MIT, © Hitesh Kumar Saini).
final class MpvPicture: NSObject, FlutterTexture {
  /// A new picture is up (called on the drawing queue).
  var onFrame: (() -> Void)?

  private let queue = DispatchQueue(label: "honu.mpv.picture", qos: .userInteractive)
  private var renderer: OpaquePointer?
  private var pool: CVPixelBufferPool?
  private var width = 0, height = 0
  /// OpenGL may not be used in the background: iOS ends the app.
  private var hidden = false
  private var observers: [NSObjectProtocol] = []

  private let lock = NSLock()
  private var latest: CVPixelBuffer?

  #if !targetEnvironment(simulator)
    private let gl = EAGLContext(api: .openGLES3) ?? EAGLContext(api: .openGLES2)
    private var cache: CVOpenGLESTextureCache?
    private var frameBuffer: GLuint = 0
  #endif

  init?(_ mpv: OpaquePointer) {
    super.init()
    guard create(mpv) else { return nil }
    mpv_render_context_set_update_callback(
      renderer,
      { context in
        let picture = Unmanaged<MpvPicture>.fromOpaque(context!).takeUnretainedValue()
        picture.queue.async { picture.draw() }
      }, Unmanaged.passUnretained(self).toOpaque())  // stopped in close()
    let center = NotificationCenter.default
    hidden = UIApplication.shared.applicationState == .background
    observers = [
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.queue.sync { self?.hide() } },
      center.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
      ) { [weak self] _ in
        self?.queue.async {
          self?.hidden = false
          self?.draw(again: true)
        }
      },
    ]
  }

  /// The film's size; drawn no bigger than the phone can show.
  func resize(_ film: CGSize) {
    let screen = UIScreen.main.nativeBounds.size
    queue.async {
      let long = max(screen.width, screen.height), short = min(screen.width, screen.height)
      let scale = min(
        1, long / max(film.width, film.height), short / min(film.width, film.height))
      let w = max(2, Int((film.width * scale).rounded()))
      let h = max(2, Int((film.height * scale).rounded()))
      guard w != self.width || h != self.height else { return }
      (self.width, self.height) = (w, h)
      self.pool = nil
      CVPixelBufferPoolCreate(
        nil, nil,
        [
          kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
          kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h,
          kCVPixelBufferMetalCompatibilityKey: true,
          kCVPixelBufferOpenGLESCompatibilityKey: true,
          kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
        ] as CFDictionary, &self.pool)
      self.draw(again: true)
    }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    return latest.map { Unmanaged.passRetained($0) }
  }

  /// Stops drawing, then [done].
  func close(_ done: @escaping () -> Void) {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers = []
    mpv_render_context_set_update_callback(renderer, nil, nil)
    queue.async {
      self.free()
      self.renderer = nil
      self.pool = nil
      done()
    }
  }

  private func draw(again: Bool = false) {
    guard let renderer = renderer else { return }
    let new =
      mpv_render_context_update(renderer) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0
    guard new || again, !hidden, let pool = pool else { return }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let buffer = made, render(renderer, buffer) else { return }
    lock.lock()
    latest = buffer
    lock.unlock()
    onFrame?()
  }

  #if targetEnvironment(simulator)
    private func create(_ mpv: OpaquePointer) -> Bool {
      strings(MPV_RENDER_API_TYPE_SW) { type in
        var params = [
          mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: type), mpv_render_param(),
        ]
        return mpv_render_context_create(&renderer, mpv, &params) >= 0
      }
    }

    private func render(_ renderer: OpaquePointer, _ buffer: CVPixelBuffer) -> Bool {
      CVPixelBufferLockBaseAddress(buffer, [])
      defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
      var size = [CInt(width), CInt(height)]
      var stride = CVPixelBufferGetBytesPerRow(buffer)
      return strings("bgr0") { format in
        size.withUnsafeMutableBytes { size in
          withUnsafeMutablePointer(to: &stride) { stride in
            var params = [
              mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: size.baseAddress),
              mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: format),
              mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: stride),
              mpv_render_param(
                type: MPV_RENDER_PARAM_SW_POINTER, data: CVPixelBufferGetBaseAddress(buffer)),
              mpv_render_param(),
            ]
            return mpv_render_context_render(renderer, &params) >= 0
          }
        }
      }
    }

    private func hide() { hidden = true }
    private func free() { mpv_render_context_free(renderer) }
  #else
    private func create(_ mpv: OpaquePointer) -> Bool {
      guard let gl = gl else { return false }
      CVOpenGLESTextureCacheCreate(nil, nil, gl, nil, &cache)
      EAGLContext.setCurrent(gl)
      defer { EAGLContext.setCurrent(nil) }
      glGenFramebuffers(1, &frameBuffer)
      var functions = mpv_opengl_init_params(
        get_proc_address: { _, name in
          guard let name = name else { return nil }
          return dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)  // RTLD_DEFAULT
        }, get_proc_address_ctx: nil)
      return strings(MPV_RENDER_API_TYPE_OPENGL) { type in
        withUnsafeMutablePointer(to: &functions) { functions in
          var params = [
            mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: type),
            mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: functions),
            mpv_render_param(),
          ]
          return mpv_render_context_create(&renderer, mpv, &params) >= 0
        }
      }
    }

    private func render(_ renderer: OpaquePointer, _ buffer: CVPixelBuffer) -> Bool {
      guard let cache = cache else { return false }
      EAGLContext.setCurrent(gl)
      defer { EAGLContext.setCurrent(nil) }
      var made: CVOpenGLESTexture?
      CVOpenGLESTextureCacheCreateTextureFromImage(
        nil, cache, buffer, nil, GLenum(GL_TEXTURE_2D), GL_RGBA, GLsizei(width), GLsizei(height),
        GLenum(GL_BGRA), GLenum(GL_UNSIGNED_BYTE), 0, &made)
      guard let texture = made else { return false }
      glBindFramebuffer(GLenum(GL_FRAMEBUFFER), frameBuffer)
      glFramebufferTexture2D(
        GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_2D),
        CVOpenGLESTextureGetName(texture), 0)
      defer {
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), 0)
        CVOpenGLESTextureCacheFlush(cache, 0)
      }
      guard glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER)) == GLenum(GL_FRAMEBUFFER_COMPLETE)
      else { return false }
      var target = mpv_opengl_fbo(
        fbo: CInt(frameBuffer), w: CInt(width), h: CInt(height), internal_format: 0)
      let ok = withUnsafeMutablePointer(to: &target) { target in
        var params = [
          mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: target), mpv_render_param(),
        ]
        return mpv_render_context_render(renderer, &params) >= 0
      }
      glFlush()
      return ok
    }

    /// Everything asked of OpenGL is done before the background begins.
    private func hide() {
      hidden = true
      EAGLContext.setCurrent(gl)
      glFinish()
      EAGLContext.setCurrent(nil)
    }

    private func free() {
      EAGLContext.setCurrent(gl)
      mpv_render_context_free(renderer)
      glDeleteFramebuffers(1, &frameBuffer)
      EAGLContext.setCurrent(nil)
    }
  #endif

  private func strings<T>(_ text: String, _ body: (UnsafeMutableRawPointer) -> T) -> T {
    let copy = strdup(text)!
    defer { Darwin.free(copy) }
    return body(copy)
  }
}
