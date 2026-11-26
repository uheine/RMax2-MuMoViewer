import Testing
import simd
@testable import RokidCore

struct StereoModeTests {
    @Test func eyeCount() {
        #expect(StereoMode.off.eyeCount == 1)
        #expect(StereoMode.sideBySide.eyeCount == 2)
        #expect(StereoMode.duplicated.eyeCount == 2)
    }

    @Test func uvRects() {
        #expect(StereoMode.off.uvRect(eye: 0) == SIMD4<Float>(0, 0, 1, 1))
        #expect(StereoMode.duplicated.uvRect(eye: 1) == SIMD4<Float>(0, 0, 1, 1))
        #expect(StereoMode.sideBySide.uvRect(eye: 0) == SIMD4<Float>(0, 0, 0.5, 1))
        #expect(StereoMode.sideBySide.uvRect(eye: 1) == SIMD4<Float>(0.5, 0, 0.5, 1))
    }

    @Test func eyeAspect() {
        #expect(abs(StereoMode.sideBySide.eyeAspect(textureAspect: 32.0 / 9) - 16.0 / 9) < 1e-5)  // Full-SBS
        #expect(abs(StereoMode.sideBySide.eyeAspect(textureAspect: 16.0 / 9) - 16.0 / 9) < 1e-5)  // Half-SBS
        #expect(abs(StereoMode.off.eyeAspect(textureAspect: 32.0 / 9) - 32.0 / 9) < 1e-5)
    }

    @Test func viewportColumns() {
        #expect(StereoMode.off.viewportColumns(eye: 0, targetWidth: 3840).width == 3840)
        let right = StereoMode.sideBySide.viewportColumns(eye: 1, targetWidth: 3840)
        #expect(right.x == 1920 && right.width == 1920)
    }
}
