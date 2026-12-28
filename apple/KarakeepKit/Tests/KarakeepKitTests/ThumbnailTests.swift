import Foundation
import Testing
import KarakeepKit

@Suite struct ThumbnailTests {
    private func bookmark(_ content: BookmarkContent, assets: [AssetRef] = []) -> Bookmark {
        Bookmark(id: "b", createdAt: .now, content: content, assets: assets)
    }

    @Test func aLinkHasItsPicture() {
        let url = URL(string: "https://example.test/a")!
        #expect(bookmark(.link(LinkContent(url: url, imageAssetId: "p"))).thumbnail == .init(assetID: "p"))
        #expect(bookmark(.link(LinkContent(url: url, imageAssetId: " "))).thumbnail == nil)
        #expect(bookmark(.link(LinkContent(url: url)), assets: [AssetRef(id: "s", assetType: "screenshot")]).thumbnail == nil)
        // arXiv's logo says nothing about the paper.
        let paper = URL(string: "https://arxiv.org/abs/2401.00001")!
        #expect(bookmark(.link(LinkContent(url: paper, imageAssetId: "p"))).thumbnail == nil)
    }

    @Test func aFileHasItselfOrItsFirstPage() {
        let page = AssetRef(id: "s", assetType: "assetScreenshot")
        #expect(bookmark(.asset(AssetContent(assetType: "image", assetId: "i"))).thumbnail == .init(assetID: "i"))
        #expect(bookmark(.asset(AssetContent(assetType: "pdf", assetId: "f")), assets: [page]).thumbnail == .init(assetID: "s", isPage: true))
        #expect(bookmark(.asset(AssetContent(assetType: "pdf", assetId: "f"))).thumbnail == nil)
        #expect(bookmark(.text(TextContent(text: "Note"))).thumbnail == nil)
    }
}
