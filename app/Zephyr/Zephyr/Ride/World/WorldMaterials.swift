// Ride/World/WorldMaterials.swift
// Zephyr
//
// The world's materials: World.metal's surfaces reading a palette texture built from Theme.World. The sky, an image
// that is both the dome round the camera and the light the scene is lit by, is SkyPainter's.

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
    let glow: any RealityKit.Material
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
        glow = make.glow()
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
        case .glow: glow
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
    /// Unlit, see-through cards spread by their geometry modifier (Glow.metal); invisible without the shaders.
    func glow() -> any RealityKit.Material {
        guard let library, let palette,
              var material = try? CustomMaterial(surfaceShader: .init(named: "glowSurface", in: library),
                                                 geometryModifier: .init(named: "glowCard", in: library), lightingModel: .unlit)
        else { return UnlitMaterial(color: .clear) }
        material.custom.texture = .init(palette)
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        material.faceCulling = .none
        return material
    }
    func card(_ shader: String, _ image: CGImage?, _ value: SIMD4<Float>, fallback: Color) -> any RealityKit.Material {
        WorldMaterials.card(shader, image: image, value: value, library: library, palette: palette)
            ?? SimpleMaterial(color: .init(fallback), isMetallic: false)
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
