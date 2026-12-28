import Foundation
import ModelIO
import simd
import SwiftUI
@testable import Zephyr

/// One of the app's models as files to look at outside the world: `.usdz` for Finder's Quick Look, `.glb` for Blender.
struct ExportModel {
    struct Part {
        var name: String
        var mesh: WorldMesh
        var color: SIMD3<Float>
        var roughness: Float = 0.8
        var metallic: Float = 0
    }

    var name: String
    var parts: [Part]

    var triangles: Int { parts.reduce(0) { $0 + $1.mesh.triangleCount } }
    var vertices: Int { parts.reduce(0) { $0 + $1.mesh.positions.count } }

    /// A scenery model's parts, painted roughly as Zephyr World's materials (look.gd's part_material) look.
    init(name: String, scenery: SceneryMeshes) {
        self.name = name
        parts = scenery.parts.filter { !$0.mesh.isEmpty }.map { part in
            let paint = Self.paints[part.name] ?? Paint([0.5, 0.5, 0.5], 0.8)
            return Part(name: part.name, mesh: part.mesh, color: paint.color, roughness: paint.roughness, metallic: paint.metallic)
        }
    }

    /// A rider and bike as they stand at rest, every piece in place, in its own paint.
    @MainActor
    init(name: String, rider: RiderAvatar) {
        self.name = name
        var parts: [Part] = []
        for (piece, transform) in zip(rider.pieces, rider.linkPieces) {
            for (k, (mesh, surface)) in piece.parts.enumerated() where !mesh.isEmpty {
                var placed = WorldMesh()
                placed.append(mesh, transform: transform)
                let c = surface.color.resolve(in: EnvironmentValues())
                parts.append(Part(name: "piece\(parts.count)_\(k)", mesh: placed, color: SIMD3(c.red, c.green, c.blue),
                                  roughness: surface.roughness, metallic: surface.metallic))
            }
        }
        self.parts = parts
    }

    struct Paint {
        var color: SIMD3<Float>
        var roughness: Float
        var metallic: Float = 0

        init(_ color: SIMD3<Float>, _ roughness: Float, metallic: Float = 0) {
            self.color = color
            self.roughness = roughness
            self.metallic = metallic
        }
    }

    static let paints: [String: Paint] = [
        "foliage": Paint([0.1, 0.17, 0.06], 0.9), "leaves": Paint([0.38, 0.52, 0.22], 0.85), "needles": Paint([0.14, 0.28, 0.13], 0.9),
        "conifer": Paint([0.12, 0.24, 0.11], 0.9), "trunk": Paint([0.34, 0.25, 0.17], 0.9), "rock": Paint([0.55, 0.55, 0.53], 0.9),
        "wall": Paint([0.9, 0.86, 0.78], 0.85), "iron": Paint([0.12, 0.12, 0.13], 0.4, metallic: 0.8), "roof": Paint([0.6, 0.29, 0.19], 0.75),
        "glass": Paint([0.05, 0.06, 0.07], 0.05), "paint": Paint([0.95, 0.94, 0.9], 0.6),
        "sprintPaint": Paint([0.18, 0.62, 0.31], 0.6), "climbPaint": Paint([0.81, 0.18, 0.16], 0.6)
    ]
}

enum ModelExport {
    // MARK: USDZ

    /// Through ModelIO, which writes USD but not its zipped package: its USDA is patched to UsdPreviewSurface's colour
    /// types (Quick Look ignores float3 colours) and metres, then packed by /usr/bin/usdzip.
    static func usdz(_ model: ExportModel, to url: URL) throws {
        let allocator = MDLMeshBufferDataAllocator()
        let asset = MDLAsset(bufferAllocator: allocator)
        for part in model.parts { asset.add(mdlMesh(part, allocator: allocator)) }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("model-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let usda = scratch.appendingPathComponent("\(model.name).usda")
        try asset.export(to: usda)
        let text = try String(contentsOf: usda, encoding: .utf8)
            .replacingOccurrences(of: "float3 inputs:diffuseColor", with: "color3f inputs:diffuseColor")
            .replacingOccurrences(of: "color4f inputs:emissiveColor = (0, 0, 0, 1)", with: "color3f inputs:emissiveColor = (0, 0, 0)")
            .replacingOccurrences(of: "    upAxis = \"Y\"", with: "    metersPerUnit = 1\n    upAxis = \"Y\"")
        try text.write(to: usda, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: url)
        try run("/usr/bin/usdzip", [url.path, usda.lastPathComponent], in: scratch)
    }

    private static func mdlMesh(_ part: ExportModel.Part, allocator: MDLMeshBufferDataAllocator) -> MDLMesh {
        let mesh = part.mesh
        let descriptor = MDLVertexDescriptor()
        let attributes = [(MDLVertexAttributePosition, MDLVertexFormat.float3, 12), (MDLVertexAttributeNormal, .float3, 12),
                          (MDLVertexAttributeTextureCoordinate, .float2, 8)]
        for (k, (name, format, stride)) in attributes.enumerated() {
            descriptor.attributes[k] = MDLVertexAttribute(name: name, format: format, offset: 0, bufferIndex: k)
            descriptor.layouts[k] = MDLVertexBufferLayout(stride: stride)
        }
        let buffers = [packed(mesh.positions), packed(mesh.normals), mesh.uvs.flatMap { [$0.x, $0.y] }]
            .map { floats in allocator.newBuffer(with: floats.withUnsafeBytes { Data($0) }, type: .vertex) }
        let indices = allocator.newBuffer(with: mesh.indices.withUnsafeBytes { Data($0) }, type: .index)
        let material = MDLMaterial(name: part.name, scatteringFunction: MDLPhysicallyPlausibleScatteringFunction())
        material.setProperty(MDLMaterialProperty(name: "baseColor", semantic: .baseColor, float3: part.color))
        material.setProperty(MDLMaterialProperty(name: "roughness", semantic: .roughness, float: part.roughness))
        material.setProperty(MDLMaterialProperty(name: "metallic", semantic: .metallic, float: part.metallic))
        let submesh = MDLSubmesh(name: part.name, indexBuffer: indices, indexCount: mesh.indices.count, indexType: .uInt32,
                                 geometryType: .triangles, material: material)
        let out = MDLMesh(vertexBuffers: buffers, vertexCount: mesh.positions.count, descriptor: descriptor, submeshes: [submesh])
        out.name = part.name
        return out
    }

    private static func packed(_ v: [SIMD3<Float>]) -> [Float] { v.flatMap { [$0.x, $0.y, $0.z] } }

    private static func run(_ tool: String, _ arguments: [String], in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardError = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    // MARK: GLB

    /// A binary glTF 2.0: one mesh, a primitive and material per part. glTF and WorldMesh both front counter-clockwise
    /// triangles with y up, so the arrays go in as they are.
    static func glb(_ model: ExportModel) throws -> Data {
        var bin = Data()
        var views: [[String: Any]] = [], accessors: [[String: Any]] = [], primitives: [[String: Any]] = []
        var materials: [[String: Any]] = []
        func add(_ bytes: Data, target: Int, accessor: [String: Any]) -> Int {
            while bin.count % 4 != 0 { bin.append(0) }
            views.append(["buffer": 0, "byteOffset": bin.count, "byteLength": bytes.count, "target": target])
            bin.append(bytes)
            accessors.append(accessor.merging(["bufferView": views.count - 1]) { a, _ in a })
            return accessors.count - 1
        }
        for part in model.parts {
            let m = part.mesh
            let low = m.positions.reduce(SIMD3(repeating: Float.infinity)) { simd_min($0, $1) }
            let high = m.positions.reduce(SIMD3(repeating: -Float.infinity)) { simd_max($0, $1) }
            let bytes = { (floats: [Float]) in floats.withUnsafeBytes { Data($0) } }
            let position = add(bytes(packed(m.positions)), target: 34962, accessor: [
                "componentType": 5126, "count": m.positions.count, "type": "VEC3",
                "min": [low.x, low.y, low.z], "max": [high.x, high.y, high.z]
            ])
            let normal = add(bytes(packed(m.normals)), target: 34962,
                             accessor: ["componentType": 5126, "count": m.normals.count, "type": "VEC3"])
            let uv = add(bytes(m.uvs.flatMap { [$0.x, $0.y] }), target: 34962,
                         accessor: ["componentType": 5126, "count": m.uvs.count, "type": "VEC2"])
            let index = add(m.indices.withUnsafeBytes { Data($0) }, target: 34963,
                            accessor: ["componentType": 5125, "count": m.indices.count, "type": "SCALAR"])
            materials.append(["name": part.name, "pbrMetallicRoughness": [
                "baseColorFactor": [part.color.x, part.color.y, part.color.z, 1],
                "metallicFactor": part.metallic, "roughnessFactor": part.roughness
            ]])
            primitives.append(["attributes": ["POSITION": position, "NORMAL": normal, "TEXCOORD_0": uv], "indices": index,
                               "material": materials.count - 1])
        }
        while bin.count % 4 != 0 { bin.append(0) }
        let gltf: [String: Any] = [
            "asset": ["version": "2.0", "generator": "Zephyr ModelGalleryTests"],
            "scene": 0, "scenes": [["nodes": [0]]], "nodes": [["name": model.name, "mesh": 0]],
            "meshes": [["name": model.name, "primitives": primitives]], "materials": materials,
            "accessors": accessors, "bufferViews": views, "buffers": [["byteLength": bin.count]]
        ]
        var json = try JSONSerialization.data(withJSONObject: gltf, options: [.sortedKeys])
        while json.count % 4 != 0 { json.append(0x20) }
        var out = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { out.append(contentsOf: $0) } }
        out.append(contentsOf: Array("glTF".utf8))
        u32(2)
        u32(12 + 8 + json.count + 8 + bin.count)
        u32(json.count)
        out.append(contentsOf: Array("JSON".utf8))
        out.append(json)
        u32(bin.count)
        out.append(contentsOf: [0x42, 0x49, 0x4E, 0x00])
        out.append(bin)
        return out
    }
}
