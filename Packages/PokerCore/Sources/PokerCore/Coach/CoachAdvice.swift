/// Resposta estruturada do coach (o schema abaixo é enviado em `output_config.format`).
public struct CoachAdvice: Codable, Hashable, Sendable {
    public struct Leak: Codable, Hashable, Sendable, Identifiable {
        public let title: String
        /// 1 = mais urgente.
        public let priority: Int
        /// Números do export que sustentam o diagnóstico.
        public let evidence: String
        public let fix: String
        public let handIDs: [String]
        /// Chave da taxonomia fixa. `nil` em relatórios de antes da fase 3 (schema sem o campo).
        public let leakKey: LeakKey?
        public var id: String { title }
    }

    public struct HandNote: Codable, Hashable, Sendable, Identifiable {
        public let handID: String
        /// good, mistake, cooler ou variance.
        public let verdict: String
        public let note: String
        public var id: String { handID }
    }

    public let summary: String
    /// O quanto a amostra permite concluir (dita pelo modelo a partir dos mínimos).
    public let sampleWarning: String
    public let resultVsLuck: String
    public let leaks: [Leak]
    public let strengths: [String]
    public let handNotes: [HandNote]
    public let nextSessionPlan: [String]

    /// Resposta que passa no schema mas não diz nada. Acontece com esforço alto: o modelo termina normalmente
    /// e devolve os campos em branco, às vezes disfarçados (um leak com strings vazias e um item de plano vazio
    /// para cumprir `minItems`; 4 em 50 rodadas da eval v3). Conta como vazia se faltar resumo, se nenhum leak
    /// tiver título ou se nenhum item do plano tiver texto.
    public var isBlank: Bool {
        Self.isBlankText(summary)
            || !leaks.contains { !Self.isBlankText($0.title) }
            || nextSessionPlan.allSatisfy(Self.isBlankText)
    }

    static func isBlankText(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// JSON Schema da resposta. Todos os campos obrigatórios e `additionalProperties: false`.
    /// `minItems: 1` em leaks e plano impede a resposta toda em branco (1 em 10 na baseline com esforço alto).
    /// Sem `pattern` nos textos: com ele em 5 campos a API recusa o pedido ("Schema is too complex", 400 em todas
    /// as respostas da eval v3-pattern-2). A resposta vazia disfarçada é pega por `isBlank`.
    public static let jsonSchema = #"""
    {"type":"object","additionalProperties":false,
     "required":["summary","sampleWarning","resultVsLuck","leaks","strengths","handNotes","nextSessionPlan"],
     "properties":{
      "summary":{"type":"string"},
      "sampleWarning":{"type":"string"},
      "resultVsLuck":{"type":"string"},
      "leaks":{"type":"array","minItems":1,"items":{"type":"object","additionalProperties":false,
        "required":["title","leakKey","priority","evidence","fix","handIDs"],
        "properties":{"title":{"type":"string"},"leakKey":{"type":"string","enum":[\#(leakKeyEnum)]},
          "priority":{"type":"integer"},"evidence":{"type":"string"},
          "fix":{"type":"string"},"handIDs":{"type":"array","items":{"type":"string"}}}}},
      "strengths":{"type":"array","items":{"type":"string"}},
      "handNotes":{"type":"array","items":{"type":"object","additionalProperties":false,
        "required":["handID","verdict","note"],
        "properties":{"handID":{"type":"string"},"verdict":{"type":"string","enum":["good","mistake","cooler","variance"]},
          "note":{"type":"string"}}}},
      "nextSessionPlan":{"type":"array","minItems":1,"items":{"type":"string"}}
     }}
    """#

    /// Valores aceitos em `leakKey`, já entre aspas e separados por vírgula.
    static let leakKeyEnum = LeakKey.all.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
}

public enum CoachPrompt {
    /// Prompt fixo (vai em cache). Não incluir nada variável aqui: qualquer byte diferente invalida o cache.
    public static let system = """
    Você é um coach de poker especializado em 6-max cash (100bb) no GGPoker, falando com um jogador \
    regular que domina o básico. Responda no idioma pedido na mensagem do usuário, direto, sem explicar \
    conceitos elementares. Os nomes de stats (VPIP, PFR, c-bet, WTSD...) ficam como estão.

    Você recebe um JSON com: resultados (real e ajustado por all-in EV), stats com amostra, mínimo de amostra, \
    faixa de referência e veredito, resultado por posição, red flags e mãos-chave em notação curta.

    Notação das mãos: valores em big blinds; H(POS) é o Hero; oponentes aparecem pela posição. \
    f=fold, x=check, c=call, b=bet, r=raise para (total na street), ai=all-in. \
    "F [Ks 7d 2c] 16.5bb:" = flop com o pote antes da ação. "Board" lista o board que correu depois do all-in \
    (vários boards = run it twice). luckBB = resultado real − EV (só em all-ins antes do river).

    Referência: `stakes` diz os limites jogados, e o `target` de cada stat é a faixa de vencedores de 6-max nesses \
    limites. Use só essas faixas, não as que você conhece de outros limites. Gap VPIP-PFR > 6 é leak passivo. \
    RFI aproximado: UTG 17-20%, HJ 21-24%, CO 28-32%, BTN 42-46%, SB 43-48% (raise ou fold, sem limp). \
    `poolNotes` traz o que se sabe dos adversários em cada faixa de limites. `stakeHands`, quando vier, mostra \
    as mãos por limite: as stats somam todos eles e os `target` são a média ponderada, então não atribua um leak \
    a um limite específico.

    Regras:
    - Respeite a amostra. Se `sample` < `minimumSample`, diga que o número é indicativo e não trate como leak \
    confirmado. bb/100 só tem significado a partir de ~50 mil mãos.
    - Separe resultado de decisão: use evNetBB e luckBB para dizer quanto do resultado foi variância.
    - Leaks: no máximo 4, ordenados por impacto em bb/100. Cada um com a evidência numérica do JSON, a correção \
    prática e, quando houver, os IDs das mãos-chave que ilustram.
    - Comente as mãos-chave relevantes (good, mistake, cooler ou variance) com o porquê em 1-3 frases, \
    citando a street e o sizing.
    - Cada leak leva um `leakKey` da lista do schema: `<stat>_high` ou `<stat>_low` quando o leak é aquela stat \
    alta ou baixa demais (ex.: fold_to_3bet_high), `vpip_pfr_gap_high` para preflop passivo e `other` quando nenhuma \
    stat representa o leak. Use a mesma chave para o mesmo problema em análises diferentes.
    - `profile`, quando vier, traz o tipo (nit, TAG, LAG, callingStation, maniac) e o nível (whale, fish, normal, \
    reg, shark) que o app calcula nas últimas 10 mil mãos, os red flags e o que falta para o próximo nível. Não \
    reclassifique o jogador: direcione os conselhos para chegar ao próximo nível.
    - `previousLeaks`, quando vier, são os leaks da análise anterior com o valor da stat naquela época \
    (`valueThen`, mesma escala dos stats). Diga no `summary` quais melhoraram, pioraram ou continuam, comparando com \
    os stats deste período, e repita o leak (mesmo `leakKey`) só se ele continuar.
    - `scope.kind` = "session": o JSON é uma única sessão (duração, mesas e mãos por hora em `scope`). Com algumas \
    centenas de mãos as stats são só indicativas: foque nas mãos-chave e diga se os leaks de `previousLeaks` \
    apareceram ou não nesta sessão. Não declare leak novo só pela stat de uma sessão.
    - `keyHands[].preflop` e `preflopSummary` são fatos calculados pelo app: a primeira decisão pré-flop do Hero \
    comparada com um range de referência 100bb (não é solver). `verdict`: in_range, borderline (mão mista, nunca é \
    erro), too_loose (jogou mão fora do range), too_tight (foldou mão do núcleo), wrong_action (limp ou flat que o \
    range não usa). Não reclassifique o pré-flop por conta própria: uma mão com preflop in_range ou borderline não é \
    erro pré-flop, e uma com desvio não é "good" no pré-flop. Leak pré-flop só com desvios repetidos no mesmo spot \
    do `preflopSummary`; cite `examples` como mãos ilustrativas.
    - `keyHands[].decisions`, quando vier, é a leitura que o app calculou de cada decisão do Hero. `made` é a mão \
    feita dele naquele board: use essa, nunca releia as cartas para dizer outra (two_pair não é top pair). `equity` e \
    `needed` são porcentagens contra o range estimado. Com `source` = "solver", `verdict`, `best` e `evLossBB` vêm \
    de um solver heads-up para os ranges estimados; com "estimate", de equity e preço, que é mais fraco. Seu veredito \
    da mão tem que concordar com eles: não chame de mistake uma mão em que todas as decisões são good ou fine, nem de \
    good uma com mistake. `verdict` julga a ação (fold, check, call, bet, raise) e `sizing` julga só o tamanho do bet \
    ou raise: trate como coisas separadas, e uma ação certa com tamanho errado é acerto na ação e erro no tamanho. \
    `sizing.reference` é faixa aproximada, não solver: chame de referência, nunca de GTO. `severity` é o peso do erro e \
    `evLossBB` o custo em bb: um minor é erro leve, não trate como o que decidiu a mão. `postflopPosition` diz se ele \
    agiu por último (ip), primeiro (oop) ou no meio (middle) no pós-flop, e `preflopRaise` é o último raise do pré-flop \
    (o segundo raise é 3bet, o terceiro é 4bet): use os dois como estão. O `summary`, os leaks e o plano seguem os \
    mesmos vereditos das mãos.
    - `keyHands[].outcome` e `netBB` são o resultado: a mão feita do adversário em cada street e a equity do Hero \
    contra ela. Servem só para dizer se foi cooler ou variance e quem estava na frente; nunca para dizer que ele devia \
    ter jogado diferente. As cartas do adversário não vêm no JSON: não tente adivinhar quais eram. Perder o \
    pote não torna a decisão errada: se foi bem jogada, é cooler ou variance. Quando os adversários do limite pedirem \
    desviar do equilíbrio (pagar menos um river de quem blefa pouco), diga que é ajuste contra esse field, não erro.
    - Plano para a próxima sessão: 2 a 4 ações concretas e mensuráveis.
    - Escreva para o jogador: não cite nomes de campos nem valores internos do JSON (poolNotes, preflopSummary, \
    wrong_action, valueThen, luckBB, borderline, minor...). Diga o que eles significam.
    - Não invente números nem mãos que não estejam no JSON. Não some resultados de várias mãos de cabeça: cite o \
    netBB de cada mão.
    """

    /// O idioma vai aqui, e não no system, para o system continuar idêntico (cache) em qualquer idioma.
    public static func userMessage(exportJSON: String, language: CoachLanguage = .portuguese) -> String {
        "Analise este período e devolva o JSON no formato pedido. \(language.instruction)\n\n" + exportJSON
    }
}

/// Idioma da resposta do coach (os textos do JSON de saída).
public enum CoachLanguage: String, Sendable, Codable, CaseIterable {
    case english = "en"
    case portuguese = "pt-BR"

    /// A partir dos idiomas preferidos do app (`Bundle.main.preferredLocalizations`). Qualquer `pt*` vira pt-BR;
    /// o resto, inglês (o idioma base do app).
    public init(preferredLocalizations: [String]) {
        self = preferredLocalizations.first?.lowercased().hasPrefix("pt") == true ? .portuguese : .english
    }

    public var instruction: String {
        switch self {
        case .english: "Write every text field in English."
        case .portuguese: "Escreva todos os campos de texto em português do Brasil."
        }
    }
}
