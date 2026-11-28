import Foundation

struct DecorItem: Identifiable {
    enum Category: String, CaseIterable, Identifiable {
        case coat = "毛色", cushion = "蒲团", ornament = "摆件"
        var id: Self { self }
    }

    let category: Category
    let key: String
    let title: String
    let subtitle: String
    let cost: Int
    let tails: Int
    let swatch: Int
    var id: String { category.rawValue + ":" + key }

    static let catalog: [Self] = [
        .init(category: .coat, key: "snow", title: "雪白", subtitle: "初见时的样子", cost: 0, tails: 1, swatch: 0xEEE4D4),
        .init(category: .coat, key: "moon", title: "月白", subtitle: "像月光落在雪上", cost: 0, tails: 3, swatch: 0xE3E7E5),
        .init(category: .coat, key: "ash", title: "霜灰", subtitle: "清晨窗上的薄霜", cost: 0, tails: 6, swatch: 0xD7CFC4),
        .init(category: .coat, key: "autumn", title: "秋金", subtitle: "九尾时的一身秋光", cost: 0, tails: 9, swatch: 0xECD2AA),
        .init(category: .coat, key: "apricot", title: "杏花", subtitle: "春雨后的第一枝", cost: 400, tails: 1, swatch: 0xF6DACF),
        .init(category: .coat, key: "dai", title: "青黛", subtitle: "远山的颜色", cost: 400, tails: 1, swatch: 0xC6D2D7),
        .init(category: .coat, key: "maple", title: "丹枫", subtitle: "秋山里的一点红", cost: 600, tails: 1, swatch: 0xDE8C52),
        .init(category: .coat, key: "jade", title: "墨玉", subtitle: "夜读时的模样", cost: 900, tails: 1, swatch: 0x36302C),
        .init(category: .cushion, key: "none", title: "不用蒲团", subtitle: "席地而坐", cost: 0, tails: 1, swatch: 0x6E645B),
        .init(category: .cushion, key: "plain", title: "素蒲团", subtitle: "最初的那一个", cost: 0, tails: 1, swatch: 0xE8DDCB),
        .init(category: .cushion, key: "reed", title: "青蒲团", subtitle: "新编的菖蒲", cost: 0, tails: 2, swatch: 0xCDD5C3),
        .init(category: .cushion, key: "cinnabar", title: "朱蒲团", subtitle: "印泥一样的暖色", cost: 0, tails: 5, swatch: 0xDDB2A3),
        .init(category: .cushion, key: "bamboo", title: "竹席", subtitle: "夏天坐着凉快", cost: 300, tails: 1, swatch: 0xE6D7AE),
        .init(category: .cushion, key: "lotus", title: "荷叶", subtitle: "坐在一片荷叶上", cost: 500, tails: 1, swatch: 0xA7BD92),
        .init(category: .cushion, key: "brocade", title: "云锦垫", subtitle: "织着金色云纹", cost: 800, tails: 1, swatch: 0x3F4C68),
        .init(category: .ornament, key: "none", title: "不摆", subtitle: "案头空着，更清静", cost: 0, tails: 1, swatch: 0x6E645B),
        .init(category: .ornament, key: "censer", title: "香炉", subtitle: "一缕轻烟", cost: 0, tails: 4, swatch: 0x6E645B),
        .init(category: .ornament, key: "scroll", title: "书卷", subtitle: "读到一半", cost: 0, tails: 7, swatch: 0xD9CCB9),
        .init(category: .ornament, key: "lamp", title: "青灯", subtitle: "夜里也亮着", cost: 0, tails: 9, swatch: 0xC2462B),
        .init(category: .ornament, key: "tea", title: "茶盏", subtitle: "青瓷，温着茶", cost: 300, tails: 1, swatch: 0xCFE0D6),
        .init(category: .ornament, key: "inkstone", title: "砚台", subtitle: "墨已磨好", cost: 500, tails: 1, swatch: 0x3A342E),
        .init(category: .ornament, key: "plum", title: "梅瓶", subtitle: "插一枝红梅", cost: 700, tails: 1, swatch: 0xE4ECEE),
        .init(category: .ornament, key: "pine", title: "小松", subtitle: "案头一棵小松", cost: 900, tails: 1, swatch: 0x6F8B5E)
    ]
}
