// WallBar: menu-bar wallpaper app. Preview from free image sources, then apply.
import AppKit
import SwiftUI
import ServiceManagement

typealias J = [String: Any]
struct Pick { var image: URL; var page: URL?; var title: String?; var credit: String?; var track: URL? = nil }
struct Err: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

func url(_ s: String?) throws -> URL { guard let s, let u = URL(string: s) else { throw Err("bad image url") }; return u }
func one<T>(_ a: [T]) throws -> T { guard let x = a.randomElement() else { throw Err("no results") }; return x }
func str(_ a: Any?) -> String? { (a as? String).flatMap { $0.isEmpty ? nil : $0 } }
func dict(_ a: Any?) -> J { a as? J ?? [:] }
func arr(_ a: Any?) -> [J] { a as? [J] ?? [] }
func int(_ a: Any?) -> Int { a as? Int ?? Int(a as? String ?? "") ?? 0 } // some APIs send sizes as strings
func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
func plain(_ s: String?) -> String? { s?.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }

let session: URLSession = {
    let c = URLSessionConfiguration.default
    c.timeoutIntervalForRequest = 30
    c.timeoutIntervalForResource = 120 // whole-download cap; a stalled 50 MB original can't hang a load
    c.urlCache = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData // images are saved by us; an HTTP cache only duplicates them
    return URLSession(configuration: c)
}()

func grab(_ s: String, _ pattern: String) -> String? {
    guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
          m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
    return String(s[r])
}

func request(_ s: String, _ headers: [String: String] = [:]) throws -> URLRequest {
    var r = URLRequest(url: try url(s))
    r.setValue("WallBar/1.0 (macOS wallpaper app)", forHTTPHeaderField: "User-Agent") // Wikimedia rejects requests without one
    for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
    return r
}
func data(_ s: String, _ headers: [String: String] = [:]) async throws -> Data {
    let (d, resp) = try await session.data(for: request(s, headers))
    if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw Err("HTTP \(h.statusCode)") }
    return d
}
func json(_ s: String, _ headers: [String: String] = [:]) async throws -> J {
    guard let j = try JSONSerialization.jsonObject(with: try await data(s, headers)) as? J else { throw Err("unexpected response") }
    return j
}

// Largest attached display in pixels, so sized providers return a sharp image.
nonisolated(unsafe) var screenPx = (3840, 2160)
func screenPixels() -> (Int, Int) { screenPx }
// Minimum wallpaper width: 85% of the display, so nothing is visibly upscaled (2570px on a 3024px MacBook screen).
func minWidth() -> Int { max(1920, screenPx.0 * 85 / 100) }
@MainActor func updateScreenPx() {
    guard let s = NSScreen.screens.max(by: { $0.frame.width < $1.frame.width }) else { return }
    screenPx = (Int(s.frame.width * s.backingScaleFactor), Int(s.frame.height * s.backingScaleFactor))
}

struct Provider {
    let name: String, icon: String, needsKey: Bool, searchable: Bool
    let fetch: (_ key: String?, _ topic: String?) async throws -> Pick
}

func commons(_ category: String, randomStart: Bool) async throws -> Pick {
    let start = randomStart ? String(format: "&gcmsort=timestamp&gcmstart=%04d-%02d-01T00:00:00Z", Int.random(in: 2008...2025), Int.random(in: 1...12)) : ""
    let j = try await json("https://commons.wikimedia.org/w/api.php?action=query&format=json&generator=categorymembers&gcmtitle=Category:\(category)&gcmtype=file&gcmlimit=50\(start)&prop=imageinfo&iiprop=url%7Csize%7Cextmetadata&iiextmetadatafilter=Artist&iiurlwidth=3840")
    let pages = dict(dict(j["query"])["pages"]).values.map(dict).filter {
        let ii = arr($0["imageinfo"]).first ?? [:]
        return int(ii["width"]) >= minWidth() && int(ii["width"]) * 5 > int(ii["height"]) * 6
    }
    let p = try one(pages), ii = arr(p["imageinfo"]).first ?? [:]
    let title = (str(p["title"])?.replacingOccurrences(of: "File:", with: "")).map { ($0 as NSString).deletingPathExtension }
    return Pick(image: try url(str(ii["thumburl"]) ?? str(ii["url"])), page: try? url(str(ii["descriptionurl"])),
                title: title, credit: plain(str(dict(dict(ii["extmetadata"])["Artist"])["value"])))
}

let providers: [Provider] = [
    Provider(name: "Bing Daily", icon: "sun.horizon", needsKey: false, searchable: false) { _, _ in
        let img = try one(arr(try await json("https://www.bing.com/HPImageArchive.aspx?format=js&idx=\(Int.random(in: 0...7))&n=8&mkt=en-US")["images"]))
        let path = (str(img["url"]) ?? "").replacingOccurrences(of: "1920x1080", with: "UHD")
        return Pick(image: try url("https://www.bing.com" + path), page: try? url(str(img["copyrightlink"])), title: str(img["title"]), credit: str(img["copyright"]))
    },
    Provider(name: "Windows Spotlight", icon: "light.max", needsKey: false, searchable: false) { _, _ in
        let j = try await json("https://fd.api.iris.microsoft.com/v4/api/selection?placement=88000820&bcnt=4&country=US&locale=en-US&fmt=json")
        let ads = arr(dict(j["batchrsp"])["items"]).compactMap { str($0["item"])?.data(using: .utf8) }
            .compactMap { try? JSONSerialization.jsonObject(with: $0) as? J }.map { dict($0["ad"]) }
        let ad = try one(ads)
        return Pick(image: try url(str(dict(ad["landscapeImage"])["asset"])),
                    page: try? url(str(ad["ctaUri"])?.replacingOccurrences(of: "microsoft-edge:", with: "")),
                    title: str(ad["title"]), credit: str(ad["copyright"]))
    },
    Provider(name: "Wikipedia Picture of the Day", icon: "book.closed", needsKey: false, searchable: false) { _, _ in
        let f = DateFormatter(); f.dateFormat = "yyyy/MM/dd"; f.timeZone = TimeZone(identifier: "UTC")
        let day = Date(timeIntervalSinceNow: -Double.random(in: 86400...(8 * 365 * 86400))) // random day, last 8 years
        let img = dict(try await json("https://api.wikimedia.org/feed/v1/wikipedia/en/featured/\(f.string(from: day))")["image"])
        return Pick(image: try url(str(dict(img["image"])["source"])), page: try? url(str(img["file_page"])),
                    title: str(dict(img["description"])["text"]), credit: str(dict(img["artist"])["text"]))
    },
    Provider(name: "Commons Featured", icon: "star.square", needsKey: false, searchable: false) { _, _ in
        try await commons("Featured_pictures_on_Wikimedia_Commons", randomStart: true)
    },
    Provider(name: "Commons Quality Images", icon: "checkmark.seal", needsKey: false, searchable: false) { _, _ in
        try await commons("Quality_images", randomStart: true)
    },
    Provider(name: "Commons Picture of the Year", icon: "trophy", needsKey: false, searchable: false) { _, _ in
        try await commons("Pictures_of_the_Year_(\(Int.random(in: 2018...2024)))", randomStart: false)
    },
    Provider(name: "NASA Images", icon: "moon.stars", needsKey: false, searchable: true) { _, topic in
        let q = try topic ?? one(["nebula", "galaxy", "earth from space", "aurora", "hubble", "saturn", "jupiter", "milky way"])
        let it = try one(arr(dict(try await json("https://images-api.nasa.gov/search?media_type=image&page_size=100&q=\(enc(q))")["collection"])["items"]))
        let meta = arr(it["data"]).first ?? [:]
        let assets = try JSONSerialization.jsonObject(with: try await data(str(it["href"]) ?? "")) as? [String] ?? []
        let img = assets.first { $0.hasSuffix("~orig.jpg") } ?? assets.first { $0.hasSuffix("~large.jpg") } // ~large is ~1920px
        return Pick(image: try url(img?.replacingOccurrences(of: "http://", with: "https://")),
                    page: try? url("https://images.nasa.gov/details/\(enc(str(meta["nasa_id"]) ?? ""))"),
                    title: str(meta["title"]), credit: str(meta["photographer"]) ?? str(meta["center"]).map { "NASA \($0)" })
    },
    Provider(name: "Wallhaven", icon: "photo.stack", needsKey: false, searchable: true) { _, topic in
        let (w, h) = screenPixels()
        let it = try one(arr(try await json("https://wallhaven.cc/api/v1/search?sorting=random&categories=100&purity=100&ratios=landscape&atleast=\(min(w, 3840))x\(min(h, 2160))\(topic.map { "&q=\(enc($0))" } ?? "")")["data"]))
        return Pick(image: try url(str(it["path"])), page: try? url(str(it["url"])), title: nil, credit: "wallhaven.cc")
    },
    Provider(name: "Cleveland Museum of Art", icon: "paintpalette", needsKey: false, searchable: true) { _, topic in
        let base = "https://openaccess-api.clevelandart.org/api/artworks/?cc0=1&has_image=1&type=Painting&q=\(enc(topic ?? "landscape"))"
        let total = int(dict(try await json(base + "&limit=1")["info"])["total"])
        guard total > 0 else { throw Err("no results") }
        let a = try one(arr(try await json(base + "&limit=20&skip=\(Int.random(in: 0..<max(1, min(total, 1000) - 20)))")["data"])
            .filter { let p = dict(dict($0["images"])["print"]); return int(p["width"]) > int(p["height"]) })
        return Pick(image: try url(str(dict(dict(a["images"])["print"])["url"])), page: try? url(str(a["url"])),
                    title: str(a["title"]), credit: str(arr(a["creators"]).first?["description"]))
    },
    Provider(name: "Rijksmuseum", icon: "photo.artframe", needsKey: false, searchable: false) { _, _ in
        // Keyless Linked Art API: page through paintings, then read one object's IIIF image.
        var page = try await json("https://data.rijksmuseum.nl/search/collection?type=painting&imageAvailable=true")
        for _ in 0..<Int.random(in: 0...6) { if let n = str(dict(page["next"])["id"]) { page = try await json(n) } }
        for it in arr(page["orderedItems"]).shuffled().prefix(6) {
            try Task.checkCancellation()
            guard let id = str(it["id"]) else { continue }
            let raw = try await data(id, ["Accept": "application/ld+json"])
            guard let iiif = grab(String(decoding: raw, as: UTF8.self), #"(https://iiif\.micr\.io/[A-Za-z0-9]+)"#) else { continue }
            let info = try await json(iiif + "/info.json")
            let w = int(info["width"]), h = int(info["height"])
            guard w >= minWidth(), w * 5 > h * 6 else { continue } // big landscape only
            let names = arr(dict(try? JSONSerialization.jsonObject(with: raw))["identified_by"])
            let title = names.first { str($0["type"]) == "Name" }.flatMap { str($0["content"]) }
            let ident = names.first { str($0["type"]) == "Identifier" }.flatMap { str($0["content"]) }
            return Pick(image: try url("\(iiif)/full/\(min(w, 3840)),/0/default.jpg"),
                        page: ident.flatMap { URL(string: "https://www.rijksmuseum.nl/en/collection/\($0)") }, title: title, credit: "Rijksmuseum")
        }
        throw Err("no landscape painting found")
    },
    Provider(name: "Smithsonian", icon: "building.columns", needsKey: false, searchable: true) { key, topic in
        let q = enc("\(topic ?? "landscape") AND online_media_type:Images AND unit_code:SAAM")
        let j: J
        do { j = try await json("https://api.si.edu/openaccess/api/v1.0/search?q=\(q)&rows=100&api_key=\(key ?? "DEMO_KEY")") }
        catch { throw Err("\(error.localizedDescription)\(key == nil ? " (DEMO_KEY is 10/hour, add a free api.data.gov key)" : "")") }
        let picks = arr(dict(j["response"])["rows"]).compactMap { row -> Pick? in
            let dn = dict(dict(row["content"])["descriptiveNonRepeating"])
            guard let m = arr(dict(dn["online_media"])["media"]).first(where: { str(dict($0["usage"])["access"]) == "CC0" }),
                  let res = arr(m["resources"]).first(where: { str($0["label"]) == "High-resolution JPEG" }),
                  max(int(res["width"]), int(res["height"])) >= minWidth(), let u = try? url(str(res["url"])) else { return nil }
            let artist = arr(dict(dict(row["content"])["freetext"])["name"]).first.flatMap { str($0["content"]) }
            return Pick(image: u, page: try? url(str(dn["record_link"])), title: str(row["title"]), credit: artist?.components(separatedBy: ",").first)
        }
        return try one(picks)
    },
    Provider(name: "NOAA Live Earth", icon: "globe.europe.africa", needsKey: false, searchable: false) { _, _ in
        // Live GOES satellite view of the US, refreshed about every 5 minutes. Public domain.
        let sat = try one(["GOES19", "GOES18"])
        return Pick(image: try url("https://cdn.star.nesdis.noaa.gov/\(sat)/ABI/CONUS/GEOCOLOR/5000x3000.jpg?t=\(Int(Date().timeIntervalSince1970) / 600)"), // live image: new URL every 10 min so it is not treated as a repeat
                    page: try? url("https://www.star.nesdis.noaa.gov/GOES/conus.php?sat=G\(sat.suffix(2))"),
                    title: "Live: United States from \(sat)", credit: "NOAA / NESDIS / STAR")
    },
    Provider(name: "Lorem Picsum", icon: "dice", needsKey: false, searchable: false) { _, _ in
        let (w, h) = screenPixels()
        return Pick(image: try url("https://picsum.photos/\(min(w, 5000))/\(min(h, 5000))?random=\(UUID().uuidString)"), page: nil, title: nil, credit: "Lorem Picsum")
    },
    Provider(name: "Unsplash", icon: "camera", needsKey: true, searchable: true) { key, topic in
        let auth = ["Authorization": "Client-ID \(key ?? "")"]
        let j = try await json("https://api.unsplash.com/photos/random?orientation=landscape&content_filter=high\(topic.map { "&query=\(enc($0))" } ?? "")", auth)
        let (w, _) = screenPixels()
        return Pick(image: try url(str(dict(j["urls"])["raw"]).map { "\($0)&w=\(w)&q=85&fm=jpg" }), page: try? url(str(dict(j["links"])["html"]).map { $0 + "?utm_source=wallbar&utm_medium=referral" }),
                    title: str(j["alt_description"]), credit: str(dict(j["user"])["name"]),
                    track: try? url(str(dict(j["links"])["download_location"])))
    },
    Provider(name: "Pexels", icon: "camera.macro", needsKey: true, searchable: true) { key, topic in
        let q = topic.map { "search?query=\(enc($0))&orientation=landscape&page=\(Int.random(in: 1...5))" } ?? "curated?page=\(Int.random(in: 1...50))"
        let p = try one(arr(try await json("https://api.pexels.com/v1/\(q)&per_page=40", ["Authorization": key ?? ""])["photos"])
            .filter { int($0["width"]) > int($0["height"]) })
        return Pick(image: try url(str(dict(p["src"])["original"])), page: try? url(str(p["url"])), title: str(p["alt"]), credit: str(p["photographer"]))
    },
]
let keyNames = ["Unsplash", "Pexels", "Smithsonian"] // Smithsonian works on DEMO_KEY (10/hour)
let topics = ["Nature", "Mountains", "Ocean", "Forest", "Sunset", "City", "Space", "Abstract", "Minimal", "Night", "Snow", "Animals", "Architecture", "Flowers"]
let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("WallBar")

// Decode only a ~1600px thumbnail for the popover: full 4K+ originals are slow and memory-heavy.
func thumbnail(_ file: URL) -> (NSImage, Int, Int)? {
    guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? J,
          let t = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary)
    else { return nil }
    return (NSImage(cgImage: t, size: NSSize(width: t.width, height: t.height)),
            int(props[kCGImagePropertyPixelWidth as String]), int(props[kCGImagePropertyPixelHeight as String]))
}

// Returns the saved full-size file, a small preview image and the full pixel size.
func download(_ u: URL) async throws -> (URL, NSImage, Int, Int) {
    let (tmp, resp) = try await session.download(for: request(u.absoluteString))
    defer { try? FileManager.default.removeItem(at: tmp) } // no-op once moved
    if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw Err("image HTTP \(h.statusCode)") }
    guard let (img, w, h) = thumbnail(tmp) else { throw Err("not an image") }
    if w < minWidth() { throw Err("low resolution (\(w)x\(h))") }
    let ratio = Double(w) / Double(h)
    if ratio < 1.2 || ratio > 2.6 { throw Err("not a landscape image (\(w)x\(h))") }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let ext = ["jpg", "jpeg", "png", "webp", "heic"].contains(u.pathExtension.lowercased()) ? u.pathExtension : "jpg"
    // New file name each time: macOS ignores setDesktopImageURL if the URL is unchanged.
    let file = dir.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).\(ext)")
    try FileManager.default.moveItem(at: tmp, to: file)
    return (file, img, w, h)
}

// Debug log: ~/Library/Logs/WallBar.log
let logQueue = DispatchQueue(label: "wallbar.log") // racing sources log at once; serialize writes
func log(_ s: String) { logQueue.async { writeLog(s) } }
private func writeLog(_ s: String) {
    let f = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/WallBar.log")
    if ((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 1_000_000 { try? FileManager.default.removeItem(at: f) } // cap at 1 MB
    let line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
    else { try? line.write(to: f, atomically: true, encoding: .utf8) }
}

struct Preview { let pick: Pick; let file: URL; let image: NSImage; let source: String }

func attempt(_ p: Provider, _ key: String?, _ topic: String?, _ skip: Set<String>) async throws -> Preview {
    let pick = try await p.fetch(key, p.searchable ? topic?.lowercased() : nil)
    // Checked before downloading, so a repeat costs one small API call, not a 5 MB image.
    if skip.contains(pick.image.absoluteString) { throw Err("no new images right now (recent ones already shown)") }
    let (file, img, _, _) = try await download(pick.image)
    return Preview(pick: pick, file: file, image: img, source: p.name)
}

@MainActor final class Model: ObservableObject {
    let d = UserDefaults.standard
    @Published var source: String { didSet { d.set(source, forKey: "source") } }
    @Published var topic: String? { didSet { d.set(topic, forKey: "topic") } }
    @Published var interval: Int { didSet { d.set(interval, forKey: "interval"); schedule() } }
    @Published var allDesktops: Bool { didSet { d.set(allDesktops, forKey: "allDesktops"); syncDesktop() } }
    @Published var preview: Preview?
    @Published var applied = false
    @Published var busy = false
    @Published var error: String?
    var timer: Timer?
    var closePopover: () -> Void = {}

    init() {
        let s = d.string(forKey: "source") ?? "Shuffle"
        source = providers.contains { $0.name == s } ? s : "Shuffle"
        topic = d.string(forKey: "topic")
        interval = d.integer(forKey: "interval")
        allDesktops = d.object(forKey: "allDesktops") as? Bool ?? true
        // Show the current wallpaper on launch if we set it last time.
        if let path = d.string(forKey: "current"), let (img, _, _) = thumbnail(URL(fileURLWithPath: path)) {
            let pick = Pick(image: URL(fileURLWithPath: path), page: d.string(forKey: "page").flatMap(URL.init(string:)),
                            title: d.string(forKey: "title"), credit: d.string(forKey: "credit"))
            preview = Preview(pick: pick, file: URL(fileURLWithPath: path), image: img, source: d.string(forKey: "csource") ?? "")
            applied = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }?.path == path
        }
        schedule()
        // macOS sets wallpaper per Space; re-apply when the user switches to a Space or a display changes.
        for n in [NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncDesktop() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncDesktop() }
        }
    }

    func syncDesktop() {
        guard allDesktops, let path = d.string(forKey: "current"), FileManager.default.fileExists(atPath: path) else { return }
        let file = URL(fileURLWithPath: path)
        for s in NSScreen.screens {
            guard let cur = NSWorkspace.shared.desktopImageURL(for: s), cur.path != path,
                  cur.path.hasPrefix(dir.path) else { continue }
            apply(file, s)
        }
    }

    func apply(_ file: URL, _ s: NSScreen) {
        try? NSWorkspace.shared.setDesktopImageURL(file, for: s, options: [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])
    }

    var saveDir: URL {
        d.string(forKey: "saveDir").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("WallBar")
    }

    func chooseSaveDir() {
        closePopover()
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Choose"; p.message = "Choose a folder to save wallpapers to."
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { d.set(u.path, forKey: "saveDir") }
    }

    func key(_ name: String) -> String? { d.string(forKey: "key.\(name)").flatMap { $0.isEmpty ? nil : $0 } }
    func usable(_ p: Provider) -> Bool { !p.needsKey || key(p.name) != nil }
    var topicsApply: Bool { source == "Shuffle" || providers.first { $0.name == source }?.searchable == true }

    func schedule() {
        timer?.invalidate(); timer = nil
        guard interval > 0 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Double(interval * 60), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.next(apply: true) }
        }
    }

    var task: Task<Void, Never>?
    var prefetchTask: Task<Void, Never>?
    var gen = 0
    var queue: [Preview] = [] // preloaded next previews, like Unsplash does
    var queueKey = ""
    var settingsKey: String { "\(source)|\(topic ?? "")|\(providers.filter(usable).count)" }

    // A click never waits: it cancels any slow load in progress and starts the new one.
    func next(apply: Bool = false) {
        log("next apply=\(apply) busy=\(busy) source=\(source) topic=\(topic ?? "-")")
        if queueKey == settingsKey, !queue.isEmpty {
            task?.cancel(); gen += 1; busy = false; error = nil
            show(queue.removeFirst(), apply: apply)
            return
        }
        task?.cancel(); gen += 1
        let my = gen
        busy = true; error = nil
        task = Task {
            do {
                let p = try await load()
                guard my == gen else { return }
                busy = false
                show(p, apply: apply)
            } catch {
                guard my == gen else { return }
                busy = false
                if !(error is CancellationError) { self.error = error.localizedDescription }
            }
        }
    }

    func show(_ p: Preview, apply: Bool) {
        preview = p; applied = false
        if apply { setWallpaper() }
        prune()
        prefetch()
    }

    func prefetch() {
        let k = settingsKey
        if queueKey != k { prefetchTask?.cancel(); prefetchTask = nil; queue = []; queueKey = k }
        guard prefetchTask == nil else { return } // already filling
        prefetchTask = Task {
            defer { prefetchTask = nil }
            while queue.count < 2, k == settingsKey, !Task.isCancelled {
                guard let p = try? await load(), k == settingsKey, !Task.isCancelled else { break }
                queue.append(p)
                prune()
            }
        }
    }

    // Images already shown (last 500, kept across launches) plus whatever is on screen or queued.
    func load() async throws -> Preview {
        let skip = Set(d.stringArray(forKey: "seen") ?? []).union(queue.map { $0.pick.image.absoluteString })
            .union([preview?.pick.image.absoluteString].compactMap { $0 })
        let p = try await loadNew(skip)
        d.set(Array(((d.stringArray(forKey: "seen") ?? []) + [p.pick.image.absoluteString]).suffix(500)), forKey: "seen")
        return p
    }

    func loadNew(_ skip: Set<String>) async throws -> Preview {
        updateScreenPx()
        let topic = topic
        if source != "Shuffle" {
            guard let p = providers.first(where: { $0.name == source }) else { throw Err("No source available") }
            var last = ""
            for _ in 1...5 { // some sources often return square, small or slow images
                try Task.checkCancellation()
                do { return try await attempt(p, key(p.name), topic, skip) }
                catch is CancellationError { throw CancellationError() }
                catch { last = "\(p.name): \(error.localizedDescription)"; log("fail \(last)") }
            }
            throw Err(last)
        }
        // Shuffle: race 4 random sources and keep the first good image, so one slow source never stalls.
        var pool = providers.filter { usable($0) && ($0.name != "Smithsonian" || key($0.name) != nil) } // DEMO_KEY is 10/hour
        if topic != nil { pool = pool.filter(\.searchable) }
        guard !pool.isEmpty else { throw Err("No source available") }
        let entrants = pool.shuffled().prefix(4).map { ($0, key($0.name)) }
        return try await withThrowingTaskGroup(of: Preview?.self) { g in
            for (p, k) in entrants {
                g.addTask {
                    do { return try await attempt(p, k, topic, skip) }
                    catch { log("fail \(p.name): \(error.localizedDescription)"); return nil }
                }
            }
            for try await r in g { if let r { g.cancelAll(); return r } }
            throw Err("\(entrants.map(\.0.name).joined(separator: ", ")) all failed, try again")
        }
    }

    func setWallpaper() {
        log("setWallpaper preview=\(preview?.file.lastPathComponent ?? "nil")")
        guard let p = preview else { return }
        do {
            for s in NSScreen.screens {
                try NSWorkspace.shared.setDesktopImageURL(p.file, for: s, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])
            }
            // Typed as String? so a missing title/credit removes the key; boxed into Any it became NSNull and
            // UserDefaults raised an exception that froze the popover.
            let info: [(String, String?)] = [("current", p.file.path), ("page", p.pick.page?.absoluteString),
                                             ("title", p.pick.title), ("credit", p.pick.credit), ("csource", p.source)]
            for (k, v) in info { d.set(v, forKey: k) }
            applied = true
            log("setWallpaper done applied=\(applied)")
            track(p)
        } catch { self.error = "Could not set wallpaper: \(error.localizedDescription)" }
    }

    // Keep recent files: the preview, the wallpaper, and others another Space may still use.
    func prune() {
        let fm = FileManager.default
        let keep: [String?] = [preview?.file.path, d.string(forKey: "current")] + queue.map { $0.file.path }
            + NSScreen.screens.map { NSWorkspace.shared.desktopImageURL(for: $0)?.path }
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
        for f in files.dropFirst(6) where !keep.contains(f.path) { try? fm.removeItem(at: f) }
    }

    // Unsplash API terms: ping download_location when the user actually uses a photo.
    func track(_ p: Preview) {
        guard let t = p.pick.track, let r = try? request(t.absoluteString, ["Authorization": "Client-ID \(key(p.source) ?? "")"]) else { return }
        session.dataTask(with: r).resume()
    }

    func save() {
        guard let p = preview else { return }
        let c = p.file
        track(p)
        let to = saveDir
        do {
            try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
            let dest = to.appendingPathComponent(c.lastPathComponent)
            if !FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.copyItem(at: c, to: dest) }
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        } catch { self.error = "Save failed: \(error.localizedDescription)" }
    }

    func editKeys() {
        closePopover()
        let a = NSAlert()
        a.messageText = "API Keys"
        a.informativeText = "Free keys: unsplash.com/developers, pexels.com/api, api.data.gov (Smithsonian). Leave empty to skip a source."
        let fields = keyNames.map { n -> NSTextField in let f = NSTextField(string: key(n) ?? ""); f.placeholderString = n; return f }
        let grid = NSGridView(views: zip(keyNames, fields).map { [NSTextField(labelWithString: $0 + ":"), $1] })
        grid.column(at: 1).width = 280
        grid.frame = NSRect(x: 0, y: 0, width: 380, height: CGFloat(keyNames.count) * 30)
        a.accessoryView = grid
        a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        for (n, f) in zip(keyNames, fields) { d.set(f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "key.\(n)") }
        objectWillChange.send()
    }

    var loginOn: Bool { SMAppService.mainApp.status == .enabled }
    func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { self.error = "Login item: \(error.localizedDescription)" }
        objectWillChange.send()
    }
}

func openPage(_ u: URL?) {
    if let u, ["https", "http"].contains(u.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(u) }
}

struct PopoverView: View {
    @ObservedObject var m: Model
    let width: CGFloat = 372

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "photo.on.rectangle.angled").foregroundStyle(Color.accentColor)
                Text("WallBar").font(.headline)
                Spacer()
                settings
            }
            previewCard
            HStack(spacing: 8) {
                Button { m.next() } label: { Label("Next", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("n").help("Load a new preview (⌘N)")
                Button { m.setWallpaper() } label: {
                    Label(m.applied ? "Current Wallpaper" : "Set as Wallpaper", systemImage: m.applied ? "checkmark" : "desktopcomputer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(m.preview == nil || m.applied || m.busy)
                Button { m.save() } label: { Image(systemName: "square.and.arrow.down") }
                    .help("Save to \(m.saveDir.lastPathComponent)").disabled(m.preview == nil)
                Button { openPage(m.preview?.pick.page) } label: { Image(systemName: "safari") }
                    .help("Open photo page").disabled(m.preview?.pick.page == nil)
            }
            .controlSize(.large)
            Text(m.error ?? " ").font(.caption).foregroundStyle(.red).lineLimit(1).help(m.error ?? "") // fixed height: popover size is set once

            heading("Topic", m.topicsApply ? nil : "not used by this source")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("Any", m.topic == nil) { m.topic = nil }
                    ForEach(topics, id: \.self) { t in chip(t, m.topic == t) { m.topic = t } }
                }
            }
            .disabled(!m.topicsApply).opacity(m.topicsApply ? 1 : 0.4)

            heading("Source", nil)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                tile("Shuffle", "shuffle", locked: false)
                ForEach(providers, id: \.name) { p in tile(p.name, p.icon, locked: !m.usable(p)) }
            }

            Divider()
            HStack {
                Text("Auto-change").font(.callout)
                Picker("", selection: $m.interval) {
                    ForEach([("Off", 0), ("Every 15 min", 15), ("Every 30 min", 30), ("Hourly", 60), ("Every 3 hours", 180), ("Daily", 1440)], id: \.1) { Text($0.0).tag($0.1) }
                }
                .labelsHidden().fixedSize()
                Spacer()
                if m.interval > 0 { Text("applies without preview").font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .padding(14)
        .frame(width: width + 28)
    }

    var previewCard: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(Color.secondary.opacity(0.15))
            if let p = m.preview {
                Image(nsImage: p.image).resizable().scaledToFill().frame(width: width, height: width * 10 / 16).clipped().allowsHitTesting(false)
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom).allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.pick.title ?? p.source).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text([p.pick.credit, p.source].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).lineLimit(1).opacity(0.85)
                }
                .foregroundStyle(.white).padding(10)
            } else if !m.busy {
                Text("Press Next to load a preview").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if m.busy {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.3))
            }
        }
        .frame(width: width, height: width * 10 / 16)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture { openPage(m.preview?.pick.page) }
        .help(m.preview?.pick.page == nil ? "" : "Open photo page")
    }

    var settings: some View {
        Menu {
            Button("API Keys…") { m.editKeys() }
            Toggle("Launch at Login", isOn: Binding(get: { m.loginOn }, set: { m.setLogin($0) }))
            Toggle("Update All Desktops", isOn: $m.allDesktops)
            Button("Save Folder: \(m.saveDir.lastPathComponent)…") { m.chooseSaveDir() }
            Button("Show Wallpaper Folder") { NSWorkspace.shared.open(dir) }
            Divider()
            Button("Quit WallBar") { NSApp.terminate(nil) }
        } label: { Image(systemName: "gearshape") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }

    func heading(_ t: String, _ note: String?) -> some View {
        HStack(spacing: 6) {
            Text(t.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if let note { Text(note).font(.caption2).foregroundStyle(.tertiary) }
        }
    }

    func chip(_ t: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { tap(); m.next() } label: {
            Text(t).font(.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(on ? Color.accentColor : Color.secondary.opacity(0.15)))
                .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    func tile(_ name: String, _ icon: String, locked: Bool) -> some View {
        let on = m.source == name
        return Button {
            if locked { m.editKeys() } else { m.source = name; m.next() }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: locked ? "lock.fill" : icon).font(.system(size: 15))
                Text(name).font(.system(size: 9.5, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 50).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.accentColor : Color.secondary.opacity(0.12)))
            .foregroundStyle(on ? Color.white : (locked ? Color.secondary : Color.primary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(locked ? "\(name): add a free API key" : name)
    }
}

// Without this, the first click in a popover of an inactive menu-bar app only focuses the window.
final class ClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class App: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let pop = NSPopover()
    let model = Model()

    func applicationDidFinishLaunching(_: Notification) {
        // Menu-bar apps have no Edit menu, so ⌘V/⌘C/⌘X/⌘A do nothing in text fields without this hidden one.
        let edit = NSMenu(title: "Edit")
        for (t, sel, k) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                            ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
                            ("Undo", Selector(("undo:")), "z")] {
            edit.addItem(NSMenuItem(title: t, action: sel, keyEquivalent: k))
        }
        let main = NSMenu(), ei = NSMenuItem()
        ei.submenu = edit; main.addItem(ei); NSApp.mainMenu = main
        item.button?.image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "WallBar")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        let vc = NSViewController()
        let hv = ClickHostingView(rootView: PopoverView(m: model))
        vc.view = hv
        vc.preferredContentSize = hv.fittingSize
        pop.contentViewController = vc
        pop.contentSize = hv.fittingSize
        pop.behavior = .transient
        model.closePopover = { [weak self] in self?.pop.performClose(nil) }
        // Storage hygiene at launch: old images, and the HTTP cache older builds left behind.
        model.prune()
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent("local.wallbar"))
        }
        if model.preview == nil { model.next() } else { model.prefetch() }
        if CommandLine.arguments.contains("--show") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.toggle() } } // open popover on launch (testing)
    }

    @objc func toggle() {
        guard let b = item.button else { return }
        if pop.isShown { pop.performClose(nil) } else {
            log("open popover")
            NSApp.activate(ignoringOtherApps: true)
            pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            pop.contentViewController?.view.window?.makeKey()
            // No focus ring on the first control (the gear); keyboard shortcuts still work.
            DispatchQueue.main.async { self.pop.contentViewController?.view.window?.makeFirstResponder(nil) }
            log("popover size=\(pop.contentSize) shown=\(pop.isShown)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { log("after 2s shown=\(self.pop.isShown) active=\(NSApp.isActive)") }
        }
    }
}

// `WallBar --selftest` fetches and downloads one image from every no-key source, plus a topic search where supported.
if CommandLine.arguments.contains("--selftest") {
    MainActor.assumeIsolated { updateScreenPx() }
    Task {
        var ok = true
        for p in providers where !p.needsKey {
            for topic in p.searchable ? [nil, "mountains"] : [nil] {
                let label = p.name + (topic.map { " [\($0)]" } ?? "")
                var errs: [String] = []
                for _ in 1...3 { // same 3 tries the app makes
                    do {
                        let t0 = Date()
                        let pick = try await p.fetch(nil, topic)
                        let t1 = Date()
                        let (f, _, w, h) = try await download(pick.image)
                        let mb = Double((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1e6
                        print("OK  ", label, String(format: "api %.1fs, image %.1fs %.1fMB", t1.timeIntervalSince(t0), Date().timeIntervalSince(t1), mb), "\(w)x\(h)", errs.isEmpty ? "" : "(after \(errs.count) retry)", "|", pick.title ?? "-", "|", pick.credit ?? "-")
                        try? FileManager.default.removeItem(at: f)
                        errs = []; break
                    } catch { errs.append(error.localizedDescription) }
                }
                if !errs.isEmpty { ok = false; print("FAIL", label, errs.joined(separator: " / ")) }
            }
        }
        exit(ok ? 0 : 1)
    }
    dispatchMain()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
