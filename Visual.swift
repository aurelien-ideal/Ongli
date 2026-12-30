import SwiftUI

struct SiteIcon: View {
    let url: String
    let enabled: Bool
    class Logo: ObservableObject { @Published var image: NSImage? }
    @StateObject private var logo = Logo()
    private static let cache = NSCache<NSString, NSImage>()
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 5
        return URLSession(configuration: config)
    }()
    var body: some View {
        let host = URL(string:url)?.host?.lowercased() ?? ""
        let label = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        ZStack {
            if let icon = logo.image {
                Image(nsImage:icon).resizable().scaledToFit().padding(3)
            } else {
                RoundedRectangle(cornerRadius:7).fill(Color(hue:Double(label.utf8.reduce(0){($0*31+Int($1))%360})/360,saturation:0.65,brightness:0.68))
                Text(label.isEmpty ? "·" : String(label.prefix(1)).uppercased()).bold().foregroundStyle(.white)
            }
        }.frame(width:30,height:30).task(id:host) {
            guard enabled else {return}
            logo.image = Self.cache.object(forKey:host as NSString)
            guard logo.image == nil, host.contains("."), !host.hasSuffix(".local"),
                  host.last?.isLetter == true, url.hasPrefix("https://"),
                  let source = URL(string:"https://"+host+"/favicon.ico") else {return}
            guard let (data,response) = try? await Self.session.data(from:source),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  data.count < 1000000, let image = NSImage(data:data), !Task.isCancelled else {return}
            Self.cache.setObject(image,forKey:host as NSString)
            logo.image = image
        }
    }
}
