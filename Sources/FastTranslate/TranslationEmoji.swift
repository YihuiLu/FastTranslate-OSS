enum TranslationEmoji {
    // Only match known labels so ordinary bracketed text stays translatable.
    // 只匹配已知表情名，让普通方括号内的文字仍可翻译。
    private static let labels = Set("""
        微笑 撇嘴 色 发呆 得意 流泪 害羞 闭嘴 睡 大哭 尴尬 发怒 调皮 呲牙 龇牙 惊讶
        难过 囧 抓狂 吐 偷笑 愉快 可爱 白眼 傲慢 困 惊恐 流汗 憨笑 悠闲 大兵 奋斗
        咒骂 疑问 嘘 晕 衰 骷髅 敲打 再见 擦汗 抠鼻 鼓掌 糗大了 坏笑 左哼哼 右哼哼
        哼 哈欠 鄙视 委屈 快哭了 快哭 阴险 亲亲 可怜 菜刀 西瓜 啤酒 篮球 乒乓 咖啡
        饭 猪头 玫瑰 凋谢 嘴唇 爱心 心碎 蛋糕 闪电 炸弹 刀 足球 瓢虫 便便 月亮 太阳
        礼物 拥抱 强 弱 握手 胜利 抱拳 勾引 拳头 差劲 爱你 NO OK 合十
        捂脸 奸笑 机智 皱眉 耶 嘿哈 吃瓜 加油 汗 天啊 Emm 社会社会 旺柴
        好的 哇 打脸 翻白眼 666 让我看看 叹气 苦涩 裂开 破涕为笑 笑脸 生病
        脸红 恐惧 失望 无语 笑哭 破涕為笑
        福 红包 發 发抖 跳跳 转圈 磕头 回头 跳绳 右太极 左太极 激动 乱舞
        献吻 左推 右推 庆祝 烟花 爆竹
        """.split(whereSeparator: \.isWhitespace))

    static func ranges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var opening: String.Index?
        for index in text.indices {
            let character = text[index]
            if character == "[" {
                opening = index
            } else if character == "]", let start = opening {
                if labels.contains(text[text.index(after: start)..<index]) {
                    ranges.append(start..<text.index(after: index))
                }
                opening = nil
            } else if isEmoji(character) {
                opening = nil
                ranges.append(index..<text.index(after: index))
            }
        }
        return ranges
    }

    private static func isEmoji(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard let first = scalars.first, first.properties.isEmoji, !scalars.contains("\u{FE0E}") else { return false }

        // Digits, # and * are emoji bases only when combined into keycaps.
        // 数字、# 和 * 只有组成键帽时才视为表情。
        if first.isASCII { return scalars.contains("\u{20E3}") }
        return first.properties.isEmojiPresentation || first.properties.isEmojiModifierBase ||
            scalars.contains("\u{FE0F}") || ["❤", "♥", "☺", "☹"].contains(character)
    }
}
