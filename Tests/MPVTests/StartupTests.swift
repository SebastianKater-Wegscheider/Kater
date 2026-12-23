#if os(macOS)
    import Libmpv
    @testable import MPVPlayback
    import Testing

    @Test @MainActor func macPlayerStartsWithoutLua() throws {
        let handle = try #require(mpv_create())
        defer { mpv_terminate_destroy(handle) }
        for (name, value) in MPVSession.startupOptions {
            try #require(mpv_set_option_string(handle, name, value) >= 0, "Rejected option \(name)")
        }
        try #require(mpv_initialize(handle) >= 0)

        // Check the effective settings, including the default-on tools that
        // still run with both config and user scripts disabled.
        for name in [
            "load-scripts", "osc", "ytdl", "load-stats-overlay", "load-console",
            "load-auto-profiles", "load-select", "load-positioning", "load-commands", "load-context-menu",
        ] {
            let value = try #require(mpv_get_property_string(handle, "options/\(name)"))
            defer { mpv_free(value) }
            #expect(String(cString: value) == "no", "Unexpected script setting for \(name)")
        }
    }
#endif
