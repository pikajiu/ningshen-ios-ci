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
        .init(category: .coat, key: "snow", title: "雪白", subtitle: "初见时的本源模样", cost: 0, tails: 1, swatch: 0xEAE3D7),
        .init(category: .coat, key: "wisteria", title: "紫藤", subtitle: "山海明月下垂落的淡紫花穗", cost: 0, tails: 3, swatch: 0xC4B0DF),
        .init(category: .coat, key: "moon", title: "竹青", subtitle: "深林晨露里的嫩竹新芽", cost: 0, tails: 6, swatch: 0xB3CEBA),
        .init(category: .coat, key: "autumn", title: "琥珀", subtitle: "九尾时的一身秋光", cost: 0, tails: 9, swatch: 0xE5C487),
        .init(category: .coat, key: "apricot", title: "桃夭", subtitle: "春雨后的第一枝", cost: 400, tails: 1, swatch: 0xE8B6B4),
        .init(category: .coat, key: "dai", title: "天青", subtitle: "雨过天青，远山微岚", cost: 400, tails: 1, swatch: 0xA8C6C8),
        .init(category: .coat, key: "maple", title: "丹枫", subtitle: "秋山里的一点红", cost: 600, tails: 1, swatch: 0xDF9B78),
        .init(category: .coat, key: "jade", title: "墨韵", subtitle: "夜读松烟，尾尖晕墨", cost: 900, tails: 1, swatch: 0x5B606B),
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
