// Ride/World/WorldMaterials.swift
// Zephyr
//
// The world's materials: World.metal's surfaces reading a palette texture built from Theme.World, plus the sky,
// painted once into an image that is both the dome round the camera and the light the scene is lit by.

import CoreGraphics
import Foundation
import Metal
import ImageIO
import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class WorldMaterials {
    let terrain: any RealityKit.Material
    let road: any RealityKit.Material
    let water: any RealityKit.Material
    let foliage: any RealityKit.Material
    let conifer: any RealityKit.Material
    let grass: any RealityKit.Material
    let leaves: any RealityKit.Material
    let needles: any RealityKit.Material
    let trunk: any RealityKit.Material
    let rock: any RealityKit.Material
    let wall: any RealityKit.Material
    let iron: any RealityKit.Material
    let roof: any RealityKit.Material
    let glass: any RealityKit.Material
    let paint: any RealityKit.Material
    let sprintPaint: any RealityKit.Material
    let climbPaint: any RealityKit.Material
    let lamp: any RealityKit.Material
    let rain: any RealityKit.Material
    /// Aeolia's land cover, painted into the terrain's textures once it's ready.
    let landCover: LandCoverTextures
    /// Shared by every shader: rewriting its atmosphere texels relights the whole world in one upload.
    let palette: TextureResource?

    /// Where the sunlight comes from (towards the sun), shared by the light, the sky and the shadows: low, about 20°,
    /// so shadows run long across the road as in late afternoon.
    nonisolated static let sunDirection = simd_normalize(SIMD3<Float>(-0.62, 0.34, 0.7))

    init() {
        palette = Self.paletteTexture()
        let make = MaterialMaker(library: MTLCreateSystemDefaultDevice()?.makeDefaultLibrary(), palette: palette)
        // Photoscanned detail (Poly Haven, CC0) under the palette: the shaders sample these slots themselves.
        let cover = LandCoverTextures()
        landCover = cover
        terrain = make.custom("terrainSurface", value: LandCover.rect, fallback: Theme.World.paint(.grass)) { material in
            material.baseColor.texture = Self.photo("ground_diff")
            material.emissiveColor.texture = Self.photo("rock_diff")
            material.ambientOcclusion.texture = Self.photo("sand_diff")
            // Aeolia's regions, and its lakeshore and quaysides, for the shader to paint the ground from.
            material.roughness.texture = cover.regions.map { .init($0) }
            material.metallic.texture = cover.shore.map { .init($0) }
        }
        road = make.custom("roadSurface", fallback: Theme.World.paint(.road)) { material in
            material.baseColor.texture = Self.photo("asphalt_diff")
            material.normal.texture = Self.photo("asphalt_nor", semantic: .normal)
            material.roughness.texture = Self.photo("asphalt_rough", semantic: .raw)
            material.emissiveColor.texture = Self.photo("pavers_diff")
            material.ambientOcclusion.texture = Self.photo("pavers_nor", semantic: .normal)
        }
        water = make.custom("waterSurface", fallback: Theme.World.paint(.water))
        // The inner canopy masses carry the same leaves, so they read as deeper foliage rather than a smooth shell.
        let leafImage = LeafTexture.image(), needleImage = LeafTexture.needles()
        foliage = make.custom("foliageSurface", sway: true, value: [0, 0.12, 0, 0], fallback: Theme.World.paint(.foliage)) {
            $0.baseColor.texture = Self.texture(leafImage)
        }
        conifer = make.custom("foliageSurface", sway: true, value: [1, 0.08, 0, 0], fallback: Theme.World.paint(.conifer)) {
            $0.baseColor.texture = Self.texture(needleImage)
        }
        grass = make.card("grassCardSurface", GrassTexture.image(), [2, 0.07, 0, 0], fallback: Theme.World.paint(.grass))
        leaves = make.card("leafCardSurface", leafImage, [3, 0.14, 1, 0], fallback: Theme.World.paint(.foliage))
        needles = make.card("leafCardSurface", needleImage, [4, 0.08, 1, 0], fallback: Theme.World.paint(.conifer))
        trunk = make.photoSolid(Theme.World.trunk, roughness: 0.9, photo: "bark_diff", meanBrightness: 0.1)
        rock = make.photoSolid(Theme.World.paint(.rock), roughness: 0.85, photo: "rock_diff", meanBrightness: 0.16)
        wall = make.photoSolid(Theme.World.wall, roughness: 0.85, photo: "plaster_diff", meanBrightness: 0.33, shader: "plasterSurface")
        iron = make.solid(Theme.World.iron, roughness: 0.45)
        roof = make.solid(Theme.World.roof, roughness: 0.75, shader: "roofSurface") { $0.baseColor.texture = Self.photo("roof_tiles_diff") }
        glass = make.solid(Theme.World.glass, roughness: 0.08, shader: "glassSurface")
        paint = make.solid(Theme.World.signWhite, roughness: 0.6)
        sprintPaint = make.solid(Theme.World.sprint, roughness: 0.6)
        climbPaint = make.solid(Theme.World.climb, roughness: 0.6)
        lamp = make.custom("lampSurface", fallback: Theme.World.sun)
        rain = make.custom("rainSurface", modifier: "rainFall", fallback: Theme.World.overcast) {
            $0.blending = .transparent(opacity: .init(floatLiteral: 1))
            $0.faceCulling = .none
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func material(for part: TilePart) -> any RealityKit.Material {
        switch part {
        case .terrain: terrain
        case .road: road
        case .water: water
        case .foliage: foliage
        case .leaves: leaves
        case .needles: needles
        case .conifer: conifer
        case .trunk: trunk
        case .rock: rock
        case .wall: wall
        case .iron: iron
        case .roof: roof
        case .glass: glass
        case .paint: paint
        case .sprintPaint: sprintPaint
        case .climbPaint: climbPaint
        case .lamp: lamp
        }
    }

    /// Alpha-tested cards (grass, leaves): a drawn grey texture the shader tints, swaying in the wind.
    static func card(_ shader: String, image: CGImage?, value: SIMD4<Float>, library: (any MTLLibrary)?,
                     palette: TextureResource?) -> CustomMaterial? {
        guard let library, let palette, let image,
              let blades = try? TextureResource(image: image, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
        else { return nil }
        let surface = CustomMaterial.SurfaceShader(named: shader, in: library)
        let modifier = CustomMaterial.GeometryModifier(named: "windSway", in: library)
        guard var material = try? CustomMaterial(surfaceShader: surface, geometryModifier: modifier, lightingModel: .lit) else {
            return nil
        }
        material.baseColor.texture = .init(blades)
        material.custom.texture = .init(palette)
        material.custom.value = value
        return material
    }

    static func texture(_ image: CGImage?) -> CustomMaterial.Texture? {
        guard let image,
              let texture = try? TextureResource(image: image, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
        else { return nil }
        return .init(texture)
    }

    /// A photo texture from the app bundle (`Ride/World/Textures`).
    static func photo(_ name: String, semantic: TextureResource.Semantic = .color) -> CustomMaterial.Texture? {
        if let compressed = CompressedTexture.load(name, semantic: semantic) { return .init(compressed) }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let texture = try? TextureResource(image: image, options: .init(semantic: semantic, mipmapsMode: .allocateAndGenerateAll))
        else { return nil }
        return .init(texture)
    }

    /// One texel per paint, in WorldPaint order, then the air and the weather (World.metal's Paint::air, ::weather).
    static func paletteImage(_ air: AirAndWeather = .clear) -> CGImage? {
        var bytes = [UInt8]()
        for paint in WorldPaint.allCases {
            let c = Theme.World.paint(paint).resolve(in: EnvironmentValues())
            bytes += [c.red, c.green, c.blue].map(byte) + [255]
        }
        bytes += [air.air.x, air.air.y, air.air.z].map(byte) + [255]
        // Sampled through the sRGB curve: encoded so the shader reads the values back linear.
        for texel in [air.weather, air.falling] {
            bytes += [texel.x, texel.y, texel.z].map { byte(AirAndWeather.encode($0)) } + [255]
        }
        return rgbaImageNonisolated(bytes, width: WorldPaint.allCases.count + 3, height: 1)
    }

    static func paletteTexture() -> TextureResource? {
        paletteImage().flatMap { try? TextureResource(image: $0, options: .init(semantic: .color)) }
    }

    /// Rewrites the air and weather every surface reads.
    func apply(_ air: AirAndWeather) {
        guard let palette, let image = Self.paletteImage(air) else { return }
        try? palette.replace(withImage: image, options: .init(semantic: .color))
    }

    private static func byte(_ value: Float) -> UInt8 { UInt8(max(0, min(255, (value * 255).rounded()))) }
}

/// Builds the world's materials on its shader library and palette.
private struct MaterialMaker {
    let library: (any MTLLibrary)?
    let palette: TextureResource?

    func custom(_ shader: String, sway: Bool = false, modifier: String? = nil, value: SIMD4<Float> = .zero, fallback: Color,
                doubleSided: Bool = false, textures: (inout CustomMaterial) -> Void = { _ in }) -> any RealityKit.Material {
        guard let library, let palette else { return SimpleMaterial(color: .init(fallback), isMetallic: false) }
        do {
            let surface = CustomMaterial.SurfaceShader(named: shader, in: library)
            let modifier = (modifier ?? (sway ? "windSway" : nil)).map { CustomMaterial.GeometryModifier(named: $0, in: library) }
            var material = try CustomMaterial(surfaceShader: surface, geometryModifier: modifier, lightingModel: .lit)
            material.custom.texture = .init(palette)
            material.custom.value = value
            if doubleSided { material.faceCulling = .none }
            textures(&material)
            return material
        } catch {
            return SimpleMaterial(color: .init(fallback), isMetallic: false)
        }
    }
    func solid(_ color: Color, roughness: Float, shader: String = "solidSurface",
               textures: (inout CustomMaterial) -> Void = { _ in }) -> any RealityKit.Material {
        let c = color.resolve(in: EnvironmentValues())
        return custom(shader, value: SIMD4(c.linearRed, c.linearGreen, c.linearBlue, roughness), fallback: color,
                      textures: textures)
    }
    func photoSolid(_ color: Color, roughness: Float, photo: String, meanBrightness: Float,
                    shader: String = "photoSolidSurface") -> any RealityKit.Material {
        let c = color.resolve(in: EnvironmentValues())
        return custom(shader, value: SIMD4(SIMD3(c.linearRed, c.linearGreen, c.linearBlue) / meanBrightness, roughness),
                      fallback: color) { $0.baseColor.texture = WorldMaterials.photo(photo) }
    }
    func card(_ shader: String, _ image: CGImage?, _ value: SIMD4<Float>, fallback: Color) -> any RealityKit.Material {
        WorldMaterials.card(shader, image: image, value: value, library: library, palette: palette)
            ?? SimpleMaterial(color: .init(fallback), isMetallic: false)
    }
}

/// The sky as an equirectangular image: deep blue overhead fading to haze at the horizon, the sun's glow, and a few
/// fair-weather clouds. Rows run from straight up (top) to straight down (bottom); columns go round from +x.
nonisolated enum SkyPainter {
    struct Palette: Sendable {
        let zenith: SIMD3<Float>
        let haze: SIMD3<Float>
        let sun: SIMD3<Float>
    }

    @MainActor
    static var palette: Palette {
        func rgb(_ color: Color) -> SIMD3<Float> {
            let c = color.resolve(in: EnvironmentValues())
            return SIMD3(c.red, c.green, c.blue)
        }
        return Palette(zenith: rgb(Theme.World.sky), haze: rgb(Theme.World.paint(.haze)), sun: rgb(Theme.World.sun))
    }

    /// `clouds` and `fog` as WeatherConditions': fair-weather cumulus at 0.12 closing to a grey deck at 1, and fog
    /// greying the lower sky as Zephyr World's does.
    static func image(width: Int, height: Int, palette: Palette, sun: SIMD3<Float>, clouds: Float = 0.12,
                      fog: Float = 0) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            let lat = (0.5 - (Float(row) + 0.5) / Float(height)) * .pi
            for column in 0..<width {
                let lon = (Float(column) + 0.5) / Float(width) * 2 * .pi
                let dir = SIMD3(cos(lon) * cos(lat), sin(lat), sin(lon) * cos(lat))
                let c = color(dir, palette: palette, sun: sun, clouds: clouds, fog: fog)
                let k = (row * width + column) * 4
                bytes[k] = UInt8(max(0, min(255, c.x * 255)))
                bytes[k + 1] = UInt8(max(0, min(255, c.y * 255)))
                bytes[k + 2] = UInt8(max(0, min(255, c.z * 255)))
            }
        }
        return WorldMaterials.rgbaImageNonisolated(bytes, width: width, height: height)
    }

    static func color(_ dir: SIMD3<Float>, palette: Palette, sun: SIMD3<Float>, clouds: Float = 0.12,
                      fog: Float = 0) -> SIMD3<Float> {
        let e = dir.y
        // How far past fair weather: 0 at the clear sky's few clouds, 1 under a full deck.
        let deck = max(0, min(1, (clouds - 0.12) / 0.88))
        let grey = SIMD3<Float>(repeating: simd_dot(palette.haze, SIMD3(0.3, 0.59, 0.11))) * 0.95
        var sky: SIMD3<Float>
        if e < 0 {
            sky = palette.haze * (0.92 - min(0.25, -e * 0.6))
        } else {
            sky = simd_mix(palette.haze, palette.zenith, SIMD3(repeating: pow(e, 0.5)))
        }
        sky = simd_mix(sky, grey, SIMD3(repeating: deck * deck))
        let toSun = max(0, simd_dot(dir, sun))
        let clear = 1 - deck
        sky += palette.sun * (pow(toSun, 8) * 0.25 + pow(toSun, 60) * 0.35) * clear
        if e > 0.015 {
            // Clouds on a plane overhead, thinning towards the horizon where they would crowd together; more of them,
            // and greyer, as the sky closes over.
            let p = SIMD2(dir.x, dir.z) / (e + 0.12) * 1.6
            let n = Float(Noise.fbm(Double(p.x), Double(p.y), octaves: 5, seed: 77))
            let low = Double(0.18 - deck * 0.55)
            let cover = smoothstep(low, low + 0.32 - Double(deck) * 0.12, Double(n)) * smoothstep(0.015, 0.2, Double(e))
            let lit = simd_mix(palette.haze * 0.92, simd_mix(SIMD3(repeating: 1), palette.sun, SIMD3(repeating: 0.3)),
                               SIMD3(repeating: (0.55 + 0.45 * toSun) * clear))
            let shade = simd_mix(lit, grey * (0.78 + 0.25 * n), SIMD3(repeating: deck))
            sky = simd_mix(sky, shade, SIMD3(repeating: Float(cover) * (0.9 + 0.1 * deck)))
        }
        sky += palette.sun * pow(toSun, 2500) * 3 * clear * clear
        // Fog greys the sky from the horizon up.
        let low = 1 - Float(smoothstep(-0.05, 0.6, Double(e)))
        return simd_mix(sky, grey * 1.05, SIMD3(repeating: fog * (0.35 + 0.6 * low)))
    }
}

nonisolated extension WorldMaterials {
    static func rgbaImageNonisolated(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

nonisolated extension WorldMesh {
    /// A sphere seen from inside, its uv matching SkyPainter's image.
    static func skyDome(radius: Float, rings: Int = 32, segments: Int = 64) -> WorldMesh {
        var mesh = WorldMesh()
        for r in 0...rings {
            let v = Float(r) / Float(rings), lat = (0.5 - v) * .pi
            for s in 0...segments {
                let u = Float(s) / Float(segments), lon = u * 2 * .pi
                let dir = SIMD3(cos(lon) * cos(lat), sin(lat), sin(lon) * cos(lat))
                mesh.vertex(dir * radius, -dir, SIMD2(u, 1 - v))
            }
        }
        let row = UInt32(segments + 1)
        for r in 0..<UInt32(rings) {
            for s in 0..<UInt32(segments) {
                let a = r * row + s, b = a + 1, c = a + row + 1, d = a + row
                mesh.triangle(a, c, b)
                mesh.triangle(a, d, c)
            }
        }
        return mesh
    }
}
