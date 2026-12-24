import Foundation
import Testing
@testable import TerminalBridgeKit

private func english<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.en, operation: body)
}

private func spanish<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.es, operation: body)
}

@Suite struct EnglishWebServerTests {
    @Test func statusAndPortRefusalsReadInEnglish() {
        english {
            #expect(WebServerStatus.stopped.title == "Stopped")
            #expect(WebServerStatus.listening(url: "http://127.0.0.1:47830", observableByNetwork: false).title
                == "Listening")
            #expect(WebServerStatus.describe(.portInUse(8080))
                == "Another app already uses port 8080. Choose another port and start again.")
            #expect(WebServerStatus.describe(.idle(minutes: 1))
                == "Paused after 1 minute without network use. Stop the server and start it again to continue.")
            #expect(WebServerPortRefusal.outOfRange.message == "Use a port between 1024 and 65535.")
            #expect(WebServerInterfaceKind.personalHotspot.rowTitle(address: "172.20.10.1", interfaceName: "bridge100")
                == "Personal Hotspot: 172.20.10.1 (bridge100)")
            #expect(WebServerInterfaceKind.wifi.networkWarning.hasPrefix(
                "No encryption: any device on this same Wi-Fi can read and change what travels"))
            #expect(WebServerScreenAwake.toggleTitle == "Keep the Screen On While Serving")
            #expect(APIKeyLabelRefusal.empty.message == "Type a name for the key, for example “editor” or “work Mac”.")
            #expect(APIKeyLabelRefusal.unsupportedLetters.message
                == "The name can only have Latin letters, digits, spaces, “.”, “_” and “-”.")
        }
        spanish {
            #expect(APIKeyLabelRefusal.unsupportedLetters.message
                == "El nombre solo admite letras latinas, cifras, espacios, «.», «_» y «-».")
            #expect(WebServerStatus.stopped.title == "Detenido")
            #expect(WebServerPortRefusal.outOfRange.message == "Usa un puerto entre 1024 y 65535.")
        }
    }

    @Test func peerLockAndKeyStorageFollowTheLanguageOfEachRead() {
        // A stored `static let` would keep whichever language was read first.
        let first = spanish { WebServerInterfaceKind.peerLockExplanation }
        let second = english { WebServerInterfaceKind.peerLockExplanation }
        #expect(first.hasPrefix("Bloqueo de equipo"))
        #expect(second.hasPrefix("Device lock: the first computer"))
        english {
            #expect(APIKeyStorageText.revokeAllTitle(count: 3) == "Revoke the 3 Keys?")
            #expect(APIKeyStorageText.revokeAllTitle(count: 1) == "Revoke the Key?")
            #expect(APIKeyStorageText.issueRefusal(liveKeys: 20)
                == "There are already 20 unexpired keys. Revoke one before creating another.")
            #expect(APIKeyStorageText.expiry(expiresAt: nil, now: .now, formatted: "") == "no expiry")
            #expect(APIKeyStorage.memoryOnly.footer.hasPrefix("This launch cannot use the app's own Keychain"))
        }
    }

    @Test func servedModelRowReadsInEnglish() {
        english {
            #expect(WebServerModelPicker.rowTitle(.beforeStart) == "Model to Serve")
            #expect(WebServerModelPicker.rowTitle(.serving) == "Served Model")
            #expect(WebServerModelPicker.statusLine(.notServed, progress: "") == "No model is being served now.")
            #expect(WebServerModelPicker.emptyList.hasPrefix("There is no model on this iPhone that can be served."))
        }
        #expect(spanish { WebServerModelPicker.rowTitle(.serving) } == "Modelo servido")
    }

    @Test func networkSendingRefusalReadsInEnglish() {
        #expect(english { NetworkOutputRefusal.windows.message }.hasPrefix(
            "Network sending uses curl and a POSIX shell pipe; it does not work on Windows (PowerShell)."))
        #expect(spanish { NetworkOutputRefusal.windows.message }.hasPrefix("El envío por red usa curl"))
    }

    @Test func macLinkingRefusalsReadInEnglish() {
        english {
            #expect(WorkerEnrollmentRefusal.denied.message == "Rejected on the iPhone.")
            #expect(WorkerEnrollmentRefusal.windowExpired.message
                == "The linking window expired (2 minutes). Open it again on the iPhone.")
        }
        #expect(spanish { WorkerEnrollmentRefusal.denied.message } == "Se rechazó en el iPhone.")
    }
}

@Suite struct EnglishProvidersTests {
    @Test func providerCardsAndRemoteTabReadInEnglish() {
        let none = CustomProviderStatus(entry: nil, hasKey: false)
        english {
            let card = ProviderCardList.cards(keyed: [], modelIDs: [:], custom: none)[0]
            #expect(card.state.spokenLabel(name: card.title) == card.title + ", No Key")
            #expect(card.detail == "Add a key to use it")
            #expect(ProviderCardState.connected.spokenTitle == "Connected, key saved but not checked")
            #expect(RemoteTabContent.emptyTitle == "No Providers Connected")
            #expect(RemoteTabContent.addProviderHint == "Opens “Providers” to save a key.")
        }
        spanish {
            #expect(ProviderCardState.noKey.title == "Sin clave")
            #expect(ProviderCardList.cards(keyed: [], modelIDs: [:], custom: none)[0].detail
                == "Añade una clave para usarlo")
        }
    }

    @Test func formChromeReadsInEnglish() {
        english {
            #expect(ProvidersFormText.title == "Providers")
            #expect(ProvidersFormText.otherTitle == "Other OpenAI-Compatible")
            #expect(ProvidersFormText.savedCount(0) == "None saved")
            #expect(ProvidersFormText.savedCount(2) == "2 saved")
            #expect(ProvidersFormText.keyField(.anthropic) == "Claude API Key")
            #expect(ProvidersFormText.linkFooter.hasSuffix(
                " or an OpenAI-compatible server. Each connected provider appears in “Select a Model” › “Remote”."))
            #expect(ProviderFormChoice.other.title == "Other OpenAI-Compatible")
        }
        #expect(spanish { ProvidersFormText.savedCount(2) } == "2 guardados")
    }

    @Test func presetNotesFollowTheLanguageOfEachRead() {
        let spanishFooter = spanish { ProvidersFormText.presetFooter(.mistral) }
        let englishFooter = english { ProvidersFormText.presetFooter(.mistral) }
        #expect(spanishFooter.hasPrefix("Se envía a la API de Mistral AI."))
        #expect(englishFooter == "Sent to the Mistral AI API. Check its data retention policy; in its console you "
            + "can turn off the use of your data to improve its services. The reply arrives whole at the end, "
            + "without appearing as it goes. Tonamox does not know its price: the approval sheet will say “Unknown "
            + "Cost” and the spend limit will not be able to check it.")
        let bedrock = english { ProviderPreset.bedrock.behaviourNote } ?? ""
        #expect(bedrock.contains("“Other OpenAI-Compatible”"))
        #expect(!bedrock.contains("«"))
        let bedrockSpanish = spanish { ProviderPreset.bedrock.behaviourNote } ?? ""
        #expect(bedrockSpanish.contains("«Otro compatible con OpenAI»"))
    }

    @Test func customProviderMessagesReadInEnglish() {
        english {
            #expect(CustomProviderSave.Refusal.missingModel.message
                == "Type the identifier of the model the server serves.")
            #expect(CustomProviderSave.Refusal.address(.containsQueryOrFragment).message
                == "The address cannot contain ? or #.")
            let plan = CustomProviderSave.plan(address: "http://192.168.1.20:8080/v1", model: "qwen3-8b",
                                               typedKey: "", hasStoredKey: false, storedKeyOrigin: nil)
            #expect((try? plan.get().message) == "Saved. Each message will ask for your permission before it is sent.")
        }
    }

    @Test func braveSearchKeyCopyReadsInEnglish() {
        english {
            #expect(BraveSearchKeyText.sectionTitle == "Web Search")
            #expect(BraveSearchKeyText.deleteConfirmation == "Delete the Brave Search API Key?")
            #expect(BraveSearchKeyText.footer.hasPrefix("When searching, the query"))
            #expect(BraveSearchKeyText.footer.hasSuffix("never in files or logs."))
        }
        #expect(spanish { BraveSearchKeyText.sectionTitle } == "Búsqueda web")
    }

    @Test func modelListLinesReadInEnglish() {
        let entry = ProviderModelEntry(id: "m", privacy: .privateInference, inputUSDPerMillion: 1.75,
                                       outputUSDPerMillion: 5.5, contextTokens: 128_000, supportsVision: true,
                                       isUncensored: true, removalDate: .distantFuture, replacementID: "n")
        english {
            #expect(ProviderModelListText.price(entry) == "Input $1.75 · Output $5.50 per million tokens")
            #expect(ProviderModelListText.context(entry) == "Context 128K tokens")
            #expect(ProviderModelListText.badges(entry) == ["Uncensored", "Vision"])
            #expect(ProviderModelListText.deprecation(entry) == "Retiring soon; replaced by n.")
            #expect(ProviderModelListText.showAll(.venice) == "See All Venice AI Models")
        }
        #expect(spanish { ProviderModelListText.price(entry) } == "Entrada US$ 1,75 · Salida US$ 5,50 por millón de tokens")
    }
}

@Suite struct EnglishMoneyAndUsageTests {
    @Test func dollarsGoBeforeTheFigureInEnglish() {
        english {
            #expect(MoneyText.usd(Decimal(string: "0.0042") ?? 0) == "$0.0042")
            #expect(MoneyText.usd(Decimal(string: "0.00001") ?? 0) == "< $0.0001")
            #expect(MoneyText.balanceUSD(Decimal(string: "1234.5") ?? 0) == "$1,234.50")
            #expect(MoneyText.diem(Decimal(string: "1.2") ?? 0) == "1.20 DIEM")
        }
        spanish {
            #expect(MoneyText.usd(Decimal(string: "0.0042") ?? 0) == "0,0042 $")
            #expect(MoneyText.usd(Decimal(string: "0.00001") ?? 0) == "< 0,0001 $")
        }
    }

    @Test func usageLineAndAccountTextReadInEnglish() {
        let facts = RemoteUsageFacts(inputTokens: 12_400, outputTokens: 503, cachedInputTokens: 900,
                                     costUSD: Decimal(string: "0.0298"), costOrigin: .priceTable)
        english {
            #expect(RemoteUsageLine.text(facts, now: .now)
                == "12,400 → 503 tokens · 900 cached · $0.0298 (table price)")
            #expect(RemoteUsageLine.spoken(facts, now: .now)
                == "Usage: 12,400 input tokens and 503 output; 900 cached; $0.0298 (table price)")
            #expect(RemoteUsageLine.cacheHit == "$0 · saved reply, nothing was sent")
            #expect(LowBalanceRule.notice(providerName: "Venice AI", balanceUSD: Decimal(string: "0.5") ?? 0,
                                          thresholdUSD: 1)
                == "Low balance on Venice AI: ≈ $0.50 left (you are warned below $1.00).")
            #expect(ProviderAccountText.thresholdLabel(1) == "Warn with balance below $1.00")
            let limit = ProviderRateLimit(metric: .requests, limit: 50, remaining: 1, resetsAt: nil)
            #expect(ProviderAccountText.remaining(limit, bucketRefill: false, now: .now) == "1 request left")
            let now = Date(timeIntervalSince1970: 1_000_000)
            #expect(ProviderAccountText.age(since: now.addingTimeInterval(-300), now: now) == "5 min ago")
        }
    }

    @Test func providerErrorsReadInEnglish() {
        let limited = RemoteHTTPFailure(status: 402, providerName: "Venice AI",
                                        body: #"{"error":"INSUFFICIENT_BALANCE"}"#)
        let unauthorized = RemoteHTTPFailure(status: 401)
        english {
            #expect(limited.message.hasPrefix("Balance used up on Venice AI (code 402). Add credits to continue."))
            #expect(unauthorized.message == "The server's key is not valid or lacks permission for this (code 401).")
        }
        #expect(spanish { unauthorized.message }
            == "La clave del servidor no es válida o no tiene permiso para esto (código 401).")
    }
}

@Suite struct EnglishBluetoothKeyboardTests {
    @Test func layoutNamesAndVerificationReadInEnglish() {
        english {
            #expect(HostKeyboardLayout.macSpanishISO.title == "Spanish - ISO")
            #expect(HostKeyboardLayout.windowsLatinAmerican.hostInputSource == "Latin American (0000080A)")
            #expect(HostKeyboardLayout.linuxSpanish.hostInputSource == "xkb es")
            #expect(HostKeyboardLayout.windowsUS.verification.summary == "Not verified on hardware.")
            #expect(HostKeyboardLayout.macUS.verification.summary.hasPrefix(
                "Verified on hardware only what the 2026-11-18 test typed"))
        }
        spanish {
            #expect(HostKeyboardLayout.macSpanishISO.title == "Español - ISO")
            #expect(HostKeyboardLayout.windowsLatinAmerican.hostInputSource == "Latinoamericano (0000080A)")
        }
    }

    @Test func inputSourceFooterNeverNestsQuotes() {
        english {
            #expect(BluetoothKeyboardText.inputSourceFooter(.macSpanishISO).hasPrefix(
                "On the computer, choose the input source “Spanish” (the Spanish - ISO layout). Not supported:"))
            #expect(BluetoothKeyboardText.inputSourceFooter(.macUS).hasPrefix(
                "On the computer, choose the input source “U.S.” or “ABC”. Not supported:"))
            #expect(BluetoothKeyboardText.inputSourceFooter(.windowsUS).hasPrefix(
                "On the computer, choose the input source “US (00000409)”."))
        }
        spanish {
            #expect(BluetoothKeyboardText.inputSourceFooter(.macSpanishISO).hasPrefix(
                "En el ordenador elige la fuente de entrada «Español - ISO». No compatibles:"))
        }
    }

    @Test func readinessAndEndingsReadInEnglish() {
        english {
            #expect(KeyboardReadiness.capsLockOn.message == "The computer has Caps Lock on; turn it off before typing.")
            #expect(KeyboardReadiness.off.message == "The Bluetooth keyboard is not turned on.")
            #expect(KeyboardTransmissionEnd.hostDisconnected.message(afterSending: 0)
                == "The computer disconnected while typing. Nothing was sent.")
            #expect(KeyboardTransmissionEnd.cancelled.message
                == "Typing was cancelled. There may be half-typed text on the computer. Delete it before going on.")
        }
        #expect(spanish { KeyboardTransmissionEnd.hostDisconnected.message(afterSending: 0) }
            == "El ordenador se desconectó mientras se tecleaba. No se ha enviado nada.")
    }

    @Test func providerSetEffortTitleReadsInEnglish() {
        let control = EffortControl(values: ["none", "low"], defaultValue: "none",
                                    valueTitles: ["none": "Mínimo del modelo"])
        #expect(english { ReasoningControlText.levelName("none", control: control) } == "Model minimum")
        #expect(spanish { ReasoningControlText.levelName("none", control: control) } == "Mínimo del modelo")
    }
}
