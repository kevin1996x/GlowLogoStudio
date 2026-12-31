import Foundation
import LogoLightCore

@MainActor
func studioLanguageTests(_ t: TestHarness) {
    t.test("studio language defaults to Simplified Chinese") {
        t.expectEqual(StudioLanguage.resolve(nil), .simplifiedChinese)
        t.expectEqual(StudioLanguage.resolve("invalid"), .simplifiedChinese)
        t.expectEqual(StudioLanguage.resolve("en"), .english)
    }
    t.test("studio AI lighting guide uses the actual mapped effects in both languages") {
        let zh = StudioLanguage.simplifiedChinese
        let en = StudioLanguage.english
        t.expectEqual(StudioAgentState.allCases.map { zh.agentEffectTitle($0) }, ["空闲 · 常亮", "工作中 · 呼吸", "等待确认 · 脉冲", "任务完成 · 心跳"])
        t.expectEqual(StudioAgentState.allCases.map { en.agentEffectTitle($0) }, ["Idle · Steady", "Working · Breathe", "Needs approval · Pulse", "Completed · Heartbeat"])
        for language in StudioLanguage.allCases {
            t.expectEqual(StudioAgentState.allCases.allSatisfy { language.agentEffectGuide.contains(language.agentEffectTitle($0)) }, true)
            t.expectEqual(language.agentEffectGuide.contains("10"), true)
        }
    }
    t.test("all mode hover hints are distinct and localized") {
        for language in StudioLanguage.allCases {
            let hints = LogoEffect.allCases.map { language.effectDescription($0) }
            t.expectEqual(Set(hints).count, LogoEffect.allCases.count)
            t.expect(hints.allSatisfy { !$0.isEmpty && $0.count < 100 })
            t.expect(!language.agentModeDescription().isEmpty)
            t.expect(!language.morseModeDescription.isEmpty)
        }
        let zh = StudioLanguage.simplifiedChinese
        let en = StudioLanguage.english
        t.expect(zh.effectDescription(.heartbeat).contains("短暂停顿"))
        t.expect(zh.effectDescription(.doubleFlash).contains("长时间"))
        t.expect(en.effectDescription(.candle).contains("low brightness"))
        t.expect(zh.effectDescription(.sound).contains("麦克风"))
        t.expect(zh.agentModeDescription().contains("空闲：常亮"))
        t.expect(en.morseModeDescription.contains("short and long"))
    }
    t.test("AI hover uses actual configured mappings, off state and completion duration") {
        let zh = StudioLanguage.simplifiedChinese
        let en = StudioLanguage.english
        let defaults = StudioAgentSettings()
        t.expectEqual(zh.agentModeDescription(defaults), "空闲：常亮  ·  工作中：呼吸\n等待确认：脉冲  ·  完成：心跳（10秒）")
        var custom = StudioAgentSettings(completionSeconds: 27)
        custom.setAppearance(.init(light: .candle), for: .idle)
        custom.setAppearance(.init(light: .lighthouse), for: .working)
        custom.setAppearance(.init(light: .heartbeat, brightness: 0), for: .waiting)
        custom.setAppearance(.init(light: .doubleFlash), for: .done)
        t.expectEqual(zh.agentModeDescription(custom), "空闲：烛光  ·  工作中：灯塔\n等待确认：熄灯  ·  完成：双闪（27秒）")
        t.expectEqual(en.agentModeDescription(custom), "Idle: Candle · Work: Lighthouse\nWait: Off · Done: Double Flash (27s)")
        t.expect(zh.agentModeDetails(custom).contains("等待确认 > 工作中 > 任务完成"))
        t.expect(en.agentModeDetails(custom).contains("Manual off"))
    }
    t.test("studio language localizes all effects and AI states") {
        t.expectEqual(LogoEffect.allCases.map { StudioLanguage.simplifiedChinese.effectTitle($0) }, ["常亮","呼吸","脉冲","心跳","声音联动","双闪","灯塔","烛光"])
        t.expectEqual(StudioAgentState.allCases.map { StudioLanguage.simplifiedChinese.agentTitle($0) }, ["空闲","工作中","等待确认","任务完成"])
        t.expectEqual(LogoEffect.allCases.map { StudioLanguage.english.effectTitle($0) }, ["Steady","Breathe","Pulse","Heartbeat","Sound","Double Flash","Lighthouse","Candle"])
    }
}
