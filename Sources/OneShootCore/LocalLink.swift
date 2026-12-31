import Foundation

/// Une prise locale entre l'app et son petit programme MCP : un fichier de ce Mac, jamais le réseau.
/// Un message d'une ligne, une réponse d'une ligne, puis on raccroche.
public enum LocalLink {
    static let most = 64 << 20

    private static func address(_ path: String) -> sockaddr_un? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { p in for (i, b) in bytes.enumerated() { p[i] = b } }
        return a
    }
    private static func with(_ path: String, _ use: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        guard var a = address(path) else { return -1 }
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }
    private static func opened() -> Int32 {
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        if s >= 0 { quieten(s) }
        return s
    }
    /// Écrire à quelqu'un qui a raccroché ne doit pas arrêter le programme.
    private static func quieten(_ s: Int32) { var on: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)); _ = fcntl(s, F_SETFD, FD_CLOEXEC) }

    static func send(_ d: Data, to s: Int32) -> Bool {
        var out = d; out.append(0x0A)
        return out.withUnsafeBytes { p in
            var at = 0
            while at < p.count { let n = write(s, p.baseAddress! + at, p.count - at); if n < 0 && errno == EINTR { continue }; if n <= 0 { return false }; at += n }
            return true
        }
    }
    static func receive(from s: Int32) -> Data? {
        var got = Data(), part = [UInt8](repeating: 0, count: 65536)
        while got.count < most {
            let n = read(s, &part, part.count)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return nil }
            if let end = part[..<n].firstIndex(of: 0x0A) { got.append(contentsOf: part[..<end]); return got }
            got.append(contentsOf: part[..<n])
        }
        return nil
    }

    /// Pose une question et attend la réponse, aussi longtemps qu'il faut. Rien si personne n'écoute. Bloque : jamais sur le fil principal.
    public static func ask(_ d: Data, at path: String) -> Data? {
        let s = opened()
        guard s >= 0 else { return nil }
        defer { close(s) }
        guard with(path, { connect(s, $0, $1) }) == 0, send(d, to: s) else { return nil }
        return receive(from: s)
    }

    /// Quelqu'un écoute-t-il à cette adresse ?
    public static func reachable(_ path: String) -> Bool {
        let s = opened()
        guard s >= 0 else { return false }
        defer { close(s) }
        return with(path) { connect(s, $0, $1) } == 0
    }

    /// Écoute à cette adresse jusqu'à `stop()`.
    public final class Listener {
        private let path: String, handle: Int32, source: DispatchSourceRead
        public init?(path: String, answer: @escaping @Sendable (Data) async -> Data) {
            let s = LocalLink.opened()
            guard s >= 0 else { return nil }
            unlink(path) // laissé par un arrêt brutal
            guard LocalLink.with(path, { bind(s, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(s, 16) == 0 else { close(s); return nil }
            self.path = path; handle = s
            source = DispatchSource.makeReadSource(fileDescriptor: s, queue: .global(qos: .userInitiated))
            source.setEventHandler {
                let c = accept(s, nil, nil)
                guard c >= 0 else { return }
                LocalLink.quieten(c)
                // Seulement les programmes de la même personne.
                var who = uid_t(), group = gid_t()
                guard getpeereid(c, &who, &group) == 0, who == getuid() else { close(c); return }
                DispatchQueue.global(qos: .userInitiated).async {
                    var wait = timeval(tv_sec: 10, tv_usec: 0)
                    setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
                    guard let asked = LocalLink.receive(from: c) else { close(c); return }
                    Task { let r = await answer(asked); DispatchQueue.global(qos: .userInitiated).async { _ = LocalLink.send(r, to: c); close(c) } }
                }
            }
            source.setCancelHandler { close(s) }
            source.resume()
        }
        public func stop() { source.cancel(); unlink(path) }
        deinit { if !source.isCancelled { source.cancel(); unlink(path) } }
    }
}
