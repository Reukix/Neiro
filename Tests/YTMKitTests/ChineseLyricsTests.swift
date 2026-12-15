import Foundation
import Testing
@testable import YTMKit

@Suite struct ChineseLyricsTests {
    @Test func cleansYouTubeNoiseFromTitlesAndRanksExactMatchFirst() {
        #expect(LyricsMatch.cleanTitle("夜に駆ける (Official Music Video)") == "夜に駆ける")
        #expect(LyricsMatch.cleanTitle("Lemon [MV] feat. Someone") == "Lemon")

        let candidates = [
            LyricsCandidate(id: "live", title: "夜に駆ける (Live Version)", artists: ["YOASOBI"], duration: 265),
            LyricsCandidate(id: "cover", title: "夜に駆ける (翻唱)", artists: ["Other"], duration: 261),
            LyricsCandidate(id: "orig", title: "夜に駆ける", artists: ["YOASOBI"], duration: 261),
        ]
        let ranked = LyricsMatch.rank(candidates, title: "夜に駆ける (Official Video)", artist: "YOASOBI", duration: 261)
        #expect(ranked.first?.id == "orig")
    }

    @Test func mergesNetEaseSyncedLyricsAndChineseTranslations() throws {
        let json = try JSON(data: Data(#"""
            {
              "lrc": { "lyric": "[00:01.430]Line one\n[00:08.831]Line two\n[00:21.295]\n" },
              "tlyric": { "lyric": "[by:translator]\n[00:01.430]第一句翻译\n[00:08.800]第二句翻译\n" }
            }
            """#.utf8))
        let lyrics = try #require(Pages.neteaseLyrics(json))
        #expect(lyrics.source == "NetEase Cloud Music")
        #expect(lyrics.isSynced)
        #expect(lyrics.lines.count == 3)
        #expect(lyrics.lines[0].text == "Line one")
        #expect(lyrics.lines[0].translation == "第一句翻译")
        #expect(lyrics.lines[1].text == "Line two")
        #expect(lyrics.lines[1].translation == "第二句翻译")
        #expect(lyrics.lines[2].text.isEmpty && lyrics.lines[2].translation == nil)
    }

    @Test func decodesQQMusicEntitiesAndSkipsSlashPlaceholders() throws {
        let json = try JSON(data: Data(#"""
            {
              "lyric": "[00:01.00]Don&apos;t stop &amp; &quot;go&quot;\n[00:05.00]Second line\n",
              "trans": "[00:01.00]//\n[00:05.00]第二句\n"
            }
            """#.utf8))
        let lyrics = try #require(Pages.qqMusicLyrics(json))
        #expect(lyrics.source == "QQ Music")
        #expect(lyrics.lines[0].text == "Don't stop & \"go\"")
        #expect(lyrics.lines[0].translation == nil)
        #expect(lyrics.lines[1].translation == "第二句")
    }

    @Test func filtersInstrumentalNotices() throws {
        let neteaseNoLyric = try JSON(data: Data(#"{"nolyric": true, "lrc": {"lyric": ""}}"#.utf8))
        #expect(Pages.neteaseLyrics(neteaseNoLyric) == nil)
        let qqInstrumental = try JSON(data: Data(#"{"lyric": "[00:00.00]此歌曲为没有填词的纯音乐，请您欣赏"}"#.utf8))
        #expect(Pages.qqMusicLyrics(qqInstrumental) == nil)
    }

    @Test func neteaseAndQQMusicPreferencesPrioritizeSelectedProvider() async throws {
        let netease = Lyrics(lines: [.init(text: "A", start: 1, translation: "甲")], source: "NetEase Cloud Music")
        let qq = Lyrics(lines: [.init(text: "A", start: 1, translation: "乙")], source: "QQ Music")
        let ytm = Lyrics(lines: [.init(text: "A", start: 1)], source: "YouTube Music")

        let pickedNetease = try await YTMClient.bestLyrics(
            preferring: .netease, timed: { ytm }, plain: { nil }, lrclib: { nil },
            netease: { netease }, qqMusic: { qq }
        )
        #expect(pickedNetease?.source == "NetEase Cloud Music")

        let pickedQQ = try await YTMClient.bestLyrics(
            preferring: .qqMusic, timed: { ytm }, plain: { nil }, lrclib: { nil },
            netease: { netease }, qqMusic: { qq }
        )
        #expect(pickedQQ?.source == "QQ Music")

        let autoFallback = try await YTMClient.bestLyrics(
            preferring: .automatic, timed: { nil }, plain: { nil }, lrclib: { nil },
            netease: { nil }, qqMusic: { qq }
        )
        #expect(autoFallback?.source == "QQ Music")
    }

    @Test func stripsLeadingStudioCreditsWithoutTouchingSongLines() throws {
        let json = try JSON(data: Data(#"""
            {
              "lrc": { "lyric": "[00:00.00]作词 : Ayase\n[00:00.50]作曲 : Ayase\n[00:01.00]编曲 : Ayase\n[00:02.00]\n[00:05.00]沈むように溶けてゆくように\n[00:10.00]二人だけの空が広がる夜に\n" },
              "tlyric": { "lyric": "[00:05.00]仿佛下沉般 仿佛融化般\n[00:10.00]在只有你我二人的广阔夜空之下\n" }
            }
            """#.utf8))
        let lyrics = try #require(Pages.neteaseLyrics(json))
        #expect(lyrics.lines.count == 2)
        #expect(lyrics.lines[0].text == "沈むように溶けてゆくように")
        #expect(lyrics.lines[0].translation == "仿佛下沉般 仿佛融化般")
        #expect(lyrics.lines[1].text == "二人だけの空が広がる夜に")
    }

    @Test func automaticPreferTranslationUpgradesForeignSongsOnly() async throws {
        let ytmJapanese = Lyrics(lines: [.init(text: "夜に駆ける", start: 1)], source: "YouTube Music")
        let ytmChinese = Lyrics(lines: [.init(text: "天青色等烟雨 而我在等你", start: 1)], source: "YouTube Music")
        let neteaseBilingual = Lyrics(lines: [.init(text: "夜に駆ける", start: 1, translation: "奔向夜晚")],
                                      source: "NetEase Cloud Music")
        let neteaseMonolingual = Lyrics(lines: [.init(text: "夜に駆ける", start: 1)], source: "NetEase Cloud Music")

        // Foreign timed lyrics upgrade to bilingual NetEase when preferTranslation is true.
        let upgraded = try await YTMClient.bestLyrics(
            preferring: .automatic, preferTranslation: true,
            timed: { ytmJapanese }, plain: { nil }, lrclib: { nil },
            netease: { neteaseBilingual }, qqMusic: { nil }
        )
        #expect(upgraded?.source == "NetEase Cloud Music")

        // If external sources have no translation, keep YouTube Music's timed lyrics.
        let keptYTM = try await YTMClient.bestLyrics(
            preferring: .automatic, preferTranslation: true,
            timed: { ytmJapanese }, plain: { nil }, lrclib: { nil },
            netease: { neteaseMonolingual }, qqMusic: { nil }
        )
        #expect(keptYTM?.source == "YouTube Music")

        // Predominantly Chinese lyrics do not query external translation providers.
        let chinese = try await YTMClient.bestLyrics(
            preferring: .automatic, preferTranslation: true,
            timed: { ytmChinese }, plain: { nil }, lrclib: { nil },
            netease: { Issue.record("NetEase asked for Chinese song"); return neteaseBilingual },
            qqMusic: { Issue.record("QQ Music asked for Chinese song"); return nil }
        )
        #expect(chinese?.source == "YouTube Music")
    }

    @Test func matchesTraditionalBilingualTitlesAndArtistAliases() {
        let aLin = LyricsCandidate(id: "205441", title: "爱，请问怎么走", artists: ["黄丽玲", "A-Lin"], duration: 268.3)
        let rankedALin = LyricsMatch.rank([aLin], title: "愛 請問怎麼走", artist: "A-Lin", duration: 268.9)
        #expect(rankedALin.first?.id == "205441")

        let eric = LyricsCandidate(
            id: "1336990251", title: "怎么了", titleAliases: ["What's Wrong"],
            artists: ["周兴哲", "Eric Chou"], duration: 321.0
        )
        let wrongEnglish = LyricsCandidate(id: "21097714", title: "What's Wrong", artists: ["Magic Slim"], duration: 257.1)
        let rankedEric = LyricsMatch.rank(
            [wrongEnglish, eric], title: "怎麼了 - What's Wrong", artist: "Eric Chou", duration: 321.1
        )
        #expect(rankedEric.map(\.id) == ["1336990251"])

        let previewClip = LyricsCandidate(id: "clip", title: "总有一天你会知道", artists: ["颜人中"], duration: 35)
        let fullTrack = LyricsCandidate(id: "full", title: "总有一天你会知道", artists: ["颜人中"], duration: 253)
        let rankedClip = LyricsMatch.rank([previewClip, fullTrack], title: "总有一天你会知道", artist: "颜人中", duration: 253.1)
        #expect(rankedClip.first?.id == "full")

        let queries = LyricsMatch.searchQueries(
            title: #"如果可以 (電影"月老"主題曲) - Red Scarf ("Till We Meet Again" Movie Theme Song)"#,
            artist: "WeiBird"
        )
        #expect(queries == ["如果可以 WeiBird", "如果可以"])
    }

    @Test func parsesCloudSearchAndQQSearchCandidates() throws {
        let neteaseJSON = try JSON(data: Data(#"""
            {
              "result": {
                "songs": [
                  {
                    "id": 1336990251,
                    "name": "怎么了",
                    "alia": ["电视剧《你有念大学吗？》片尾曲"],
                    "tns": ["What's Wrong"],
                    "ar": [{ "name": "周兴哲", "alias": ["Eric Chou"], "tns": [] }],
                    "dt": 321000
                  }
                ]
              }
            }
            """#.utf8))
        let neCandidates = Pages.neteaseCandidates(neteaseJSON)
        #expect(neCandidates.count == 1)
        #expect(neCandidates[0].titleAliases.contains("What's Wrong"))
        #expect(neCandidates[0].artists.contains("Eric Chou"))
        #expect(neCandidates[0].duration == 321.0)

        let qqFallbackJSON = try JSON(data: Data(#"""
            {
              "data": {
                "song": {
                  "list": [
                    {
                      "mid": "0010ibBn4bYFTk",
                      "name": "夜的第七章",
                      "subtitle": "",
                      "interval": 228,
                      "singer": [{ "name": "周杰伦", "title": "周杰伦" }]
                    }
                  ]
                }
              }
            }
            """#.utf8))
        let qqCandidates = Pages.qqMusicCandidates(qqFallbackJSON)
        #expect(qqCandidates.count == 1)
        #expect(qqCandidates[0].id == "0010ibBn4bYFTk")
        #expect(qqCandidates[0].duration == 228)
    }

    @Test func decodesQQBase64RPCNumericEntitiesAndStripsHeaderAndPromo() throws {
        let rawLRC = """
            [ti:晴天]
            [00:00.00]晴天 - 周杰伦 (Jay Chou)
            [00:02.25]词：周杰伦
            [00:04.50]曲：周杰伦
            [00:29.26]故事的小黄花
            [00:32.71]从出生那年就飘着
            [98:59.409]本歌曲来自〖网易音乐人〗
            """
        let rawTrans = """
            [kana:1テスト]
            [00:29.26]Small yellow flower of the story
            [00:32.71]Floating since the year I was born
            """
        let rpcJSON = try JSON(data: Data("""
            {
              "req": {
                "data": {
                  "lyric": "\(Data(rawLRC.utf8).base64EncodedString())",
                  "trans": "\(Data(rawTrans.utf8).base64EncodedString())"
                }
              }
            }
            """.utf8))
        let lyrics = try #require(Pages.qqMusicLyrics(rpcJSON))
        #expect(lyrics.isSynced)
        #expect(lyrics.lines.map(\.text) == ["故事的小黄花", "从出生那年就飘着"])
        #expect(lyrics.lines[0].translation == "Small yellow flower of the story")

        // Numeric entities inside timestamps (e.g. `&#58;`, `&#46;`, `&#10;`) decode before LRC parsing.
        let encodedJSON = try JSON(data: Data(#"""
            {
              "lyric": "[00&#58;01&#46;50]Hello&#32;world&#10;[00&#58;05&#46;00]It&#x27;s&#32;synced"
            }
            """#.utf8))
        let encodedLyrics = try #require(Pages.qqMusicLyrics(encodedJSON))
        #expect(encodedLyrics.isSynced)
        #expect(encodedLyrics.lines.map(\.text) == ["Hello world", "It's synced"])
        #expect(encodedLyrics.lines.map(\.start) == [1.5, 5.0])
    }

    @Test func splitsMixedLatinCJKArtistAndFiltersTranslationAndSpacedCredits() throws {
        // QQ Music often concatenates English and Chinese artist names without whitespace (e.g. "Eric周兴哲").
        let qqEric = LyricsCandidate(id: "qq1", title: "怎么了", artists: ["Eric周兴哲"], duration: 321)
        let other = LyricsCandidate(id: "other", title: "怎么了", artists: ["某翻唱"], duration: 321)
        let scoreQQ = LyricsMatch.score(qqEric, title: "怎麼了", artist: "Eric Chou", duration: 321)
        let scoreOther = LyricsMatch.score(other, title: "怎麼了", artist: "Eric Chou", duration: 321)
        #expect(scoreQQ > scoreOther)

        // Translation credit lines at 00:00 must not attach onto the first verse, and spaced credit keys strip cleanly.
        let json = try JSON(data: Data(#"""
            {
              "lrc": { "lyric": "[00:00.00]吉  他：关天天\n[00:00.10]混  音：刘城函\n[00:00.25]First verse\n[00:05.00]Second verse\n" },
              "tlyric": { "lyric": "[00:00.20]翻译：某译者\n[00:05.00]第二句译文\n" }
            }
            """#.utf8))
        let lyrics = try #require(Pages.neteaseLyrics(json))
        #expect(lyrics.lines.map(\.text) == ["First verse", "Second verse"])
        #expect(lyrics.lines[0].translation == nil)
        #expect(lyrics.lines[1].translation == "第二句译文")
    }

    @Test func rejectsWrongArtistAndSubstringTitleCollisions() {
        // Reproduces "Say (《不为人知的故事》电视剧陈铭生人物曲)" by 曹杨 falsely matching unrelated NetEase hits.
        #expect(LyricsMatch.cleanTitle("Say (《不为人知的故事》电视剧陈铭生人物曲)") == "Say")
        #expect(LyricsMatch.cleanTitle("Say (《不为人知的故事》陈铭生人物曲)") == "Say")
        #expect(LyricsMatch.cleanTitle("Dream (Forever)") == "Dream (Forever)")
        #expect(LyricsMatch.cleanTitle("Time (Lost)") == "Time (Lost)")

        let wrongNetEaseCandidates = [
            LyricsCandidate(id: "zhangjie", title: "Everything Will Say Goodbye",
                            titleAliases: ["网络剧《盛势》主题曲"], artists: ["张杰"], duration: 230.3),
            LyricsCandidate(id: "onerepublic", title: "Say (All I Need)", artists: ["OneRepublic"], duration: 230.6),
            LyricsCandidate(id: "ruel", title: "Say", artists: ["Ruel"], duration: 227.0),
            LyricsCandidate(id: "keshi", title: "Say", artists: ["keshi"], duration: 181.6),
            LyricsCandidate(id: "sayonara", title: "Sayonara", artists: ["星野源"], duration: 205.0),
            LyricsCandidate(id: "otherCaoYang", title: "轻红", artists: ["曹杨Young"], duration: 228.8),
        ]
        #expect(LyricsMatch.rank(
            wrongNetEaseCandidates,
            title: "Say (《不为人知的故事》电视剧陈铭生人物曲)",
            artist: "曹杨",
            duration: 225.0
        ).isEmpty)

        // Exact QQ Music match passes with highest priority even alongside wrong-artist candidates.
        let rightCandidate = LyricsCandidate(
            id: "000aIz7v1hRWgq", title: "Say", titleAliases: ["《不为人知的故事》电视剧陈铭生人物曲"],
            artists: ["曹杨"], duration: 226.0
        )
        let rankedWithRight = LyricsMatch.rank(
            wrongNetEaseCandidates + [rightCandidate],
            title: "Say (《不为人知的故事》电视剧陈铭生人物曲)",
            artist: "曹杨",
            duration: 225.0
        )
        #expect(rankedWithRight.map(\.id) == ["000aIz7v1hRWgq"])

        // Same-script different artists must be rejected even with identical title and duration.
        let wrongChineseCover = LyricsCandidate(id: "c1", title: "晴天", artists: ["某翻唱歌手"], duration: 269.0)
        #expect(LyricsMatch.rank([wrongChineseCover], title: "晴天", artist: "周杰伦", duration: 269.0).isEmpty)

        let wrongSharedFirstName = LyricsCandidate(id: "c2", title: "Gravity", artists: ["John Legend"], duration: 245.0)
        #expect(LyricsMatch.rank([wrongSharedFirstName], title: "Gravity", artist: "John Mayer", duration: 245.0).isEmpty)

        // Short Latin title must not cross-script match an unrelated Chinese artist either.
        let chineseSay = LyricsCandidate(id: "c3", title: "Say", artists: ["曹杨"], duration: 226.0)
        #expect(LyricsMatch.rank([chineseSay], title: "Say", artist: "John Mayer", duration: 229.0).isEmpty)

        // 35s preview clips must be rejected when full track duration is known.
        let onlyClip = LyricsCandidate(id: "clip", title: "总有一天你会知道", artists: ["颜人中"], duration: 35.0)
        #expect(LyricsMatch.rank([onlyClip], title: "总有一天你会知道", artist: "颜人中", duration: 253.0).isEmpty)
    }

    @Test func preservesLegitimateCrossScriptPinyinNameOrderAndSubtitles() {
        // Cross-script Romanized artist → Chinese artist with exact CJK title & matching duration.
        let jayQQ = LyricsCandidate(id: "jay", title: "夜的第七章", artists: ["周杰伦", "潘儿"], duration: 228.0)
        let latinCover = LyricsCandidate(id: "cover", title: "夜的第七章", artists: ["KenYl"], duration: 226.0)
        let rankedJay = LyricsMatch.rank([latinCover, jayQQ], title: "夜的第七章", artist: "Jay Chou", duration: 228.6)
        #expect(rankedJay.map(\.id) == ["jay"])

        // Cross-script Romanized artist → Japanese/Chinese artist on distinctive Latin title with tight duration.
        let lemonQQ = LyricsCandidate(id: "lemon", title: "Lemon", artists: ["米津玄師"], duration: 256.0)
        #expect(LyricsMatch.rank([lemonQQ], title: "Lemon", artist: "Kenshi Yonezu", duration: 255.0).map(\.id) == ["lemon"])

        // Reversed first/last Latin names and Pinyin matching.
        let utada = LyricsCandidate(id: "utada", title: "First Love", artists: ["Utada Hikaru"], duration: 258.0)
        #expect(LyricsMatch.rank([utada], title: "First Love", artist: "Hikaru Utada", duration: 258.0).map(\.id) == ["utada"])

        let ronghao = LyricsCandidate(id: "li", title: "年少有为", artists: ["李荣浩"], duration: 279.0)
        #expect(LyricsMatch.rank([ronghao], title: "年少有为", artist: "Ronghao Li", duration: 279.0).map(\.id) == ["li"])

        // Same-artist parenthetical subtitle still matches cleanly.
        let subtitleTrack = LyricsCandidate(id: "sub", title: "天空之外 (季风吹向大海)", artists: ["曹杨"], duration: 284.0)
        #expect(LyricsMatch.rank([subtitleTrack], title: "天空之外", artist: "曹杨", duration: 284.0).map(\.id) == ["sub"])
    }

    @Test func stripsExtendedStudioCreditsAndCopyrightNotice() throws {
        let json = try JSON(data: Data(#"""
            {
              "lyric": "[00:00.09]Say (《不为人知的故事》电视剧陈铭生人物曲) - 曹杨\n[00:04.07]词：张赢\n[00:08.77]人声录音师：徐威\n[00:10.10]弦乐团：Orchestra\n[00:10.31]弦乐录音师 ：李巍\n[00:10.97]小提琴：王温迪\n[00:11.35]混音工程师：顾潇予\n[00:11.87]制作协力：王凡兮\n[00:12.12]音乐统筹：尹可佳\n[00:12.31]音乐制作公司：某传媒\n[00:12.94]项目统筹：陈尧天\n[00:13.37]版权运营：张振\n[00:14.04]出品发行：某公司\n[00:14.66][未经著作权人书面许可，严禁以任何方式使用或发布。未经授权，本作品禁止用于人工智能(AI)的训练。违者必究!]\n[00:18.00][Line 1]\n[00:21.03][Line 2]\n"
            }
            """#.utf8))
        let lyrics = try #require(Pages.qqMusicLyrics(json))
        #expect(lyrics.lines.map(\.text) == ["[Line 1]", "[Line 2]"])
        #expect(lyrics.lines.map(\.start) == [18.0, 21.03])
    }
}

extension Live {
    /// Live check against NetEase Cloud Music and QQ Music for Traditional/bilingual/Chinese/Japanese tracks.
    @Test func chineseLyricsProviders() async throws {
        let aLinNE = try #require(try await live.neteaseLyrics(title: "愛 請問怎麼走", artist: "A-Lin", duration: 268.9))
        #expect(aLinNE.isSynced && aLinNE.lines.count > 10)
        let aLinQQ = try #require(try await live.qqMusicLyrics(title: "愛 請問怎麼走", artist: "A-Lin", duration: 268.9))
        #expect(aLinQQ.isSynced && aLinQQ.lines.count > 10)

        let ericNE = try #require(
            try await live.neteaseLyrics(title: "怎麼了 - What's Wrong", artist: "Eric Chou", duration: 321.1)
        )
        #expect(ericNE.isSynced && ericNE.lines.count > 10)
        let ericQQ = try #require(
            try await live.qqMusicLyrics(title: "怎麼了 - What's Wrong", artist: "Eric Chou", duration: 321.1)
        )
        #expect(ericQQ.isSynced && ericQQ.lines.count > 10)

        let jayQQ = try #require(try await live.qqMusicLyrics(title: "夜的第七章", artist: "Jay Chou", duration: 228.6))
        #expect(jayQQ.isSynced && jayQQ.lines.count > 10)

        let yanNE = try #require(try await live.neteaseLyrics(title: "总有一天你会知道", artist: "颜人中", duration: 253.1))
        #expect(yanNE.isSynced && yanNE.lines.count > 10)
        #expect(yanNE.lines.allSatisfy { ($0.start ?? 0) < 3600 })

        let yoasobiQQ = try #require(try await live.qqMusicLyrics(title: "夜に駆ける", artist: "YOASOBI", duration: 261))
        #expect(yoasobiQQ.isSynced && yoasobiQQ.hasTranslation)

        // NetEase lacks this QQ-exclusive OST; it must return nil instead of a wrong track so QQ fallback succeeds.
        let sayTitle = "Say (《不为人知的故事》电视剧陈铭生人物曲)"
        let sayNE = try await live.neteaseLyrics(title: sayTitle, artist: "曹杨", duration: 225)
        #expect(sayNE == nil)
        let sayFallback = try #require(
            try await live.lyrics(nil, title: sayTitle, artist: "曹杨", album: nil, duration: 225, preferring: .netease)
        )
        #expect(sayFallback.source == "QQ Music")
        #expect(sayFallback.isSynced && sayFallback.lines.count > 15)
        #expect(sayFallback.lines.first?.text.contains("未经著作权人") == false)
    }
}
