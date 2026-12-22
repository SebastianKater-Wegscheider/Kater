// Part of the private iOS 15 build only. Insert into the pinned DependencyBuilder.
    func materialize(_ dependency: Dependency, slice: Slice, arch: String) throws -> URL {
        try require(slice.id == "ios" && slice.minimumOS == "15.0" && arch == "arm64", "Expected iOS 15 arm64")

        // Validate the upstream SDK and its public headers against their original binary.
        // Only the headers and pkg-config files are copied to the iOS 15 build.
        let original = Slice(id: slice.id, platform: slice.platform, variant: slice.variant,
                             architectures: [arch], sdk: slice.sdk, minimumOS: "16.0",
                             machOPlatform: slice.machOPlatform)
        let reference = try materializeReference(dependency, slice: original, arch: arch)
        let replacements = inputs.root.appendingPathComponent("TouchInputs")
        var digests: [String: String] = [:]
        for runtime in dependency.runtime {
            let input = replacements.appendingPathComponent(runtime.target + ".a")
            digests[runtime.target] = try digest(input)
        }
        let key = try fingerprint([
            "reference": fingerprint(tree(reference, excluding: ["record.json"])),
            "target": slice.triple(arch),
            "inputs": fingerprint(digests)
        ])
        return try store.node(stage: "products", name: "touch/\(dependency.id)/ios-arm64", key: key) { output in
            try mkdir(output.appendingPathComponent("lib"))
            for entry in ["include", "lib/pkgconfig"] {
                try fm.copyItem(at: reference.appendingPathComponent(entry), to: output.appendingPathComponent(entry))
            }
            var count = 0
            for runtime in dependency.runtime {
                let input = replacements.appendingPathComponent(runtime.target + ".a")
                let dest = output.appendingPathComponent("lib/" + runtime.library)
                try fm.copyItem(at: input, to: dest)
                try require(digest(dest) == digests[runtime.target], "Playback library changed during build")
                count += try MachO.validate(dest, slice: slice, arch: arch).count
            }
            let paired = try JSONDecoder().decode(DependencyEvidence.self,
                from: Data(contentsOf: reference.appendingPathComponent("coverage.json")))
            try write(DependencyEvidence(component: dependency.id, slice: slice.id, architecture: arch,
                sdkDigest: paired.sdkDigest, runtimeDigests: digests, objectCount: count,
                headerCount: paired.headerCount, headerOverrides: paired.headerOverrides,
                binarySource: "Locally built iOS 15 development inputs with paired upstream SDK headers"),
                output.appendingPathComponent("coverage.json"))
            return ["all-linked-MachO-objects", "platform", "minimum-OS", "local-library-digests"]
        }
    }
