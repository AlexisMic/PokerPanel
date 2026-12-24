// Gerado por scripts/preflop-tables.py; não edite à mão.
// Fonte: GTOpen (Apache 2.0) commit 818e7be, 6-max 100bb, rake 5% com cap de 10bb no modo GG Network, open 2,5bb
// (SB 3bb), 3bet 3x em posição e 4,2x fora. 1.039 iterações, gap somado de 0,0085bb.

extension PreflopRanges {
    /// Open de cada posição.
    static let rfiTable: [Position: PreflopRange] = [
        .utg: .init(weightedCore: "99+, A3s+, KTs+, QTs+, JTs, ATo+, KQo",
                  borderline: "44:12, 55:0, 66:76, 77:64, 88, A2s, K4s:0, K5s:41, K6s:63, K7s:64, K8s-K9s, Q8s:6, Q9s, J9s:0, T9s:35, 87s:19, 54s:44, A4o:0, A5o:9, A8o:0, A9o:49, KTo:65, KJo, QTo:10, QJo"),
        .hj: .init(weightedCore: "77+, A2s+, K8s+, Q9s+, JTs, ATo+, KJo+, QJo",
                  borderline: "33:7, 44:21, 55:11, 66, K3s:0, K4s:90, K5s-K7s, Q5s:0, Q6s:6, Q7s:5, Q8s, J8s:39, J9s, T8s:0, T9s, 98s:0, 87s:29, 76s:0, 54s:45, A4o:0, A5o:39, A6o-A7o:0, A8o:42, A9o, KTo, QTo:92, JTo:28"),
        .co: .init(weightedCore: "55+, A2s+, K4s+, Q8s+, J8s+, T8s+, 98s, A9o+, KTo+, QTo+, JTo",
                  borderline: "33:16, 44:78, K2s:15, K3s, Q4s:15, Q5s-Q7s, J6s:71, J7s, T7s:67, 97s:16, 86s:0, 87s:39, 76s:25, 65s:22, 54s:28, A4o:7, A5o, A6o:14, A7o:68, A8o, K9o, Q9o:9, J9o:8, T9o:0"),
        .btn: .init(weightedCore: "33+, A2s+, K2s+, Q4s+, J5s+, T6s+, 97s+, 86s+, 76s, 65s, A5o+, K9o+, Q9o+, J9o+, T9o",
                  borderline: "22:77, Q2s:84, Q3s, J3s:11, J4s, T5s:71, 95s:11, 96s, 85s:28, 75s, 64s:73, 54s:86, A3o:94, A4o, K6o:0, K7o:80, K8o, Q8o:27, J8o:24, T8o:60, 98o:9"),
        .sb: .init(weightedCore: "22+, A2s+, K2s+, Q3s+, J6s+, T6s+, 96s+, 85s+, 75s+, 64s+, 54s, A4o+, K8o+, Q9o+, J9o+, T9o",
                  borderline: "Q2s, J3s:7, J4s-J5s, T4s:14, T5s:27, 95s:34, 74s, 63s:7, 53s:90, 43s:7, A3o, K7o:10, Q8o:53, J8o:76, T8o:94, 98o, 87o:25"),
    ]

    /// 3bet contra um open sem callers. `flat` é o que o solver paga das mãos que também dão 3bet.
    static let threeBetTable: [Matchup: (threeBet: PreflopRange, flat: PreflopRange)] = [
        Matchup(hero: .hj, opener: .utg): (
            .init(weightedCore: "JJ:94, QQ:95, KK+, AJs:93, AQs+, KJs, KQs:95, AKo",
                  borderline: "66:11, 77:6, 88:23, 99:21, TT:56, A3s:8, A4s:93, A5s:65, A6s:53, A7s:0, A8s:29, A9s:28, ATs:85, K9s:6, KTs:86, QJs:11, 76s:42, 65s:11, 54s:25, AJo:22, AQo:92, KQo:67"),
            .init(weightedCore: "JJ:6, QQ:5, AJs:6, KQs:5",
                  borderline: "TT:5")
        ),
        Matchup(hero: .co, opener: .utg): (
            .init(weightedCore: "TT:77, JJ:85, QQ:92, KK+, ATs:87, AJs:79, AQs:94, AKs, KTs-KJs:88, KQs:83, AKo",
                  borderline: "66-77:11, 88:26, 99:25, A3s:12, A4s:91, A5s:66, A6s:55, A7s:7, A8s:41, A9s:24, K9s:7, QTs:6, QJs:57, JTs:9, 76s:39, 65s:13, 54s:18, AJo:29, AQo:87, KJo:6, KQo:75"),
            .init(weightedCore: "JJ:15, QQ:8, AJs:21, AQs:6, KJs:12, KQs:17",
                  borderline: "99:7, TT:19, ATs:9, KTs:9, QJs:6, AQo:9")
        ),
        Matchup(hero: .btn, opener: .utg): (
            .init(weightedCore: "TT:62, JJ:68, QQ:85, KK+, ATs:70, AQs:93, AKs, KTs:76, KJs:63, KQs:51, QJs:71, AQo:66, AKo:93",
                  borderline: "55:6, 66:15, 77:17, 88:26, 99:44, A3s:20, A4s:91, A5s:68, A6s:39, A7s:10, A8s:46, A9s:48, AJs:42, K5s:8, K8s:5, K9s:22, QTs:43, JTs:26, 76s:30, 65s:19, 54s:24, AJo:43, KJo:6, KQo:71"),
            .init(weightedCore: "99:33, TT:38, JJ:32, QQ:15, ATs:30, AJs:58, AQs:7, KTs:23, KJs:37, KQs:49, AQo:33, AKo:7",
                  borderline: "66:10, 77:8, 88:26, A5s:16, QJs:26, JTs:30, 65s:15, KQo:16")
        ),
        Matchup(hero: .sb, opener: .utg): (
            .init(weightedCore: "TT:53, JJ:68, QQ:77, KK+, ATs:75, AQs:54, AKs, KTs:79, KJs:82, KQs, QJs, AQo:81, AKo",
                  borderline: "55:6, 66:14, 77:20, 88:31, 99:36, A3s:69, A4s:84, A5s:94, A9s:9, AJs:35, QTs:19, JTs:31, 54s:31, AJo:8, KQo:34"),
            .init(weightedCore: "TT:47, JJ:32, QQ:23, ATs:25, AJs:65, AQs:46, KTs:20, KJs:18, AQo:19, KQo:15",
                  borderline: "66:10, 88:17, 99:42, JTs:5, 54s:16")
        ),
        Matchup(hero: .bb, opener: .utg): (
            .init(weightedCore: "KK+, A3s:68, A4s:54, A6s:53, AKs, QJs:73, JTs:64",
                  borderline: "44:5, 55:9, 66:11, 77:7, 88:16, TT:5, JJ:29, QQ:48, A5s:32, A7s:18, A8s:38, A9s:37, ATs:27, AJs:7, AQs:9, K6s:5, K8s:44, K9s:23, KJs:11, KQs:7, Q9s:38, QTs:10, J9s:8, 97s:6, 76s:21, 64s:23, 65s:37, 53s:15, 54s:13, 43s:32, ATo:31, AJo:10, AQo:6, AKo:47, KJo:9, KQo:37"),
            .init(weightedCore: "44:95, 55:91, 66:89, 77:93, 88:84, TT:95, JJ:71, QQ:52, A3s:32, A4s:46, A5s:68, A6s:47, A7s:82, A8s:62, A9s:63, ATs:73, AJs:93, AQs:91, K9s:76, KJs:89, KQs:93, Q9s:61, QTs:90, QJs:27, J9s:91, JTs:36, 97s:94, 76s:78, 65s:63, 54s:87, ATo:69, AJo:90, AQo:94, AKo:53, KQo:63",
                  borderline: "K6s:25, K8s:46, 64s:75, 53s:83, 43s:55, KJo:89")
        ),
        Matchup(hero: .co, opener: .hj): (
            .init(weightedCore: "TT:91, JJ:92, QQ+, ATs:94, AJs:79, AQs+, KTs:86, KJs, KQs:92, QJs:93, AQo:95, AKo",
                  borderline: "33:6, 66:22, 77:11, 88:37, 99:42, A3s:30, A4s, A5s:80, A6s:53, A7s:16, A8s:52, A9s:54, K9s:14, QTs:11, JTs:21, 76s:38, 65s:10, 54s:18, AJo:63, KJo:17, KQo:95"),
            .init(weightedCore: "TT:9, JJ:8, ATs:6, AJs:21, KTs:14, KQs:8",
                  borderline: "99:6, QJs:7")
        ),
        Matchup(hero: .btn, opener: .hj): (
            .init(weightedCore: "99:55, TT:68, JJ:75, QQ:95, KK+, A4s:92, A5s:76, ATs:70, AQs+, KJs:94, KQs:69, QTs, QJs:63, AQo:64, AKo, KQo:85",
                  borderline: "33:13, 44:6, 66:19, 77:27, 88:45, A2s:6, A3s:39, A6s:48, A7s:39, A8s:75, A9s:80, AJs:46, K5s-K7s:0, K9s:46, KTs:26, JTs:49, T9s:6, 76s:36, 65s:10, 54s:14, ATo:5, AJo:73, KTo:7, KJo:25, QJo:8"),
            .init(weightedCore: "99:44, TT:32, JJ:25, QQ:5, ATs:30, AJs:54, KTs:74, KJs:6, KQs:31, QJs:37, AQo:36",
                  borderline: "33:8, 44:20, 66:13, 77:12, 88:31, A5s:16, A9s:13, JTs:36, 65s:9, AJo:7, KQo:15")
        ),
        Matchup(hero: .sb, opener: .hj): (
            .init(weightedCore: "TT:60, JJ:74, QQ:92, KK+, ATs:56, AQs:62, AKs, KTs:75, KJs, KQs:83, QJs:94, AQo:88, AKo, KQo:74",
                  borderline: "66:31, 77:23, 88:29, 99:49, A3s:89, A4s:83, A5s, A9s:49, AJs:28, K9s:23, QTs:76, JTs:80, 54s:0, AJo:32, KJo:13"),
            .init(weightedCore: "99:51, TT:40, JJ:26, QQ:8, ATs:44, AJs:72, AQs:38, KTs:24, KQs:17, QJs:5, JTs:8, AQo:12",
                  borderline: "66:9, 88:35, KQo:25")
        ),
        Matchup(hero: .bb, opener: .hj): (
            .init(weightedCore: "JJ:56, QQ:86, KK+, A3s:87, A6s:82, A7s:65, AKs, QJs:58, JTs:66, T9s:72, AKo:91, KQo:52",
                  borderline: "44:7, 66:14, 77:25, 99-TT:15, A4s:23, A5s:46, A8s:24, A9s:18, ATs:34, AQs:43, K4s:55, K5s:8, K6s:17, KJs:46, Q8s:68, Q9s:26, QTs:40, J8s:9, J9s:22, 76s:16, 64s:17, 65s:11, 53s:51, 54s:11, 43s:55, ATo:14, AJo:7, KJo:28, QJo:20"),
            .init(weightedCore: "44:93, 66:86, 77:75, 99-TT:85, JJ:44, QQ:14, A3s:13, A4s:77, A5s:54, A6s:18, A7s:35, A8s:76, A9s:82, ATs:66, AQs:57, K6s:82, KJs:54, Q9s:74, QTs:60, QJs:42, J9s:78, JTs:34, T9s:28, 76s:83, 64s:82, 65s:89, 54s:88, ATo:86, AJo:93, AKo:9, KJo:72, KQo:48, QJo:79",
                  borderline: "K4s:16, K5s:89, Q8s:15, J8s:26, 53s:48, 43s:39")
        ),
        Matchup(hero: .btn, opener: .co): (
            .init(weightedCore: "88:64, 99:71, TT:81, JJ:90, QQ+, A4s, A5s:88, A9s:67, ATs:82, AJs:64, AQs+, KJs, KQs:94, QTs:95, QJs:64, JTs:69, AJo:88, AQo:80, AKo, KQo:83",
                  borderline: "33:14, 55:19, 66:34, 77:29, A2s:15, A3s:67, A6s:46, A7s:23, A8s:87, K8s:7, K9s:83, KTs:44, Q9s:27, T9s:13, 76s:26, 65s:7, 54s:11, ATo:91, KTo:11, KJo:61, QJo:52"),
            .init(weightedCore: "33:8, 66:15, 77:20, 88:34, 99:29, TT:19, JJ:10, A5s:11, A9s:32, ATs:18, AJs:36, KTs:56, KQs:6, QJs:36, JTs:31, AQo:20, KQo:17",
                  borderline: "55:5, K9s:8, AJo:12")
        ),
        Matchup(hero: .sb, opener: .co): (
            .init(weightedCore: "88:62, 99:55, TT:74, JJ:94, QQ+, A9s:89, AQs:93, AKs, KTs:58, KJs:84, KQs:65, QTs, QJs:91, JTs, AQo:91, AKo, KQo",
                  borderline: "66:52, 77:15, A3s:81, A4s-A5s, A6s:33, A7s:5, A8s:18, ATs:49, AJs:47, K9s:91, Q9s:8, J9s:6, T9s:9, AJo:89, KJo:59"),
            .init(weightedCore: "88:38, 99:45, TT:26, JJ:6, A9s:11, ATs:51, AJs:53, AQs:7, KTs:42, KJs:16, KQs:35, QJs:9, AJo-AQo:9",
                  borderline: "66:15, 77:21")
        ),
        Matchup(hero: .bb, opener: .co): (
            .init(weightedCore: "JJ:77, QQ+, A3s:87, A4s:77, A5s:62, A6s:86, AQs+, K4s:73, Q6s:63, J8s:83, J9s:80, T9s:81, AKo, KQo:64",
                  borderline: "44:9, 66:31, 77:9, 88:14, 99:32, TT:31, A2s:21, A7s:10, A8s:13, A9s:11, ATs:27, K3s:5, K6s:41, KTs:10, KJs:32, KQs:19, Q8s:8, Q9s:21, QTs:12, QJs:29, J7s:6, JTs:43, T7s:77, 97s:11, 87s:10, 76s:19, 64s:6, 53s:35, 43s:40, ATo:16, AQo:15, KTo:11, KJo:31, QTo:29, QJo:36, JTo:17"),
            .init(weightedCore: "44:91, 66:69, 77:91, 88:86, 99:68, TT:69, JJ:23, A2s:79, A3s:13, A4s:23, A5s:38, A6s:14, A7s:90, A8s:87, A9s:89, ATs:73, K3s:94, K4s:27, K6s:59, KTs:90, KJs:68, KQs:81, Q6s:36, Q8s:92, Q9s:79, QTs:88, QJs:71, J8s:17, J9s:20, JTs:57, T9s:19, 97s:89, 87s:90, 76s:81, 64s:94, 53s:65, 43s:59, ATo:84, AQo:85, KTo:89, KJo:69, KQo:36, QTo:71, QJo:64",
                  borderline: "J7s:25, T7s:7, JTo:80")
        ),
        Matchup(hero: .sb, opener: .btn): (
            .init(weightedCore: "77:79, 88:84, 99:86, TT+, A4s-A5s, A9s:52, ATs:81, AJs+, K9s, KTs-KJs:78, KQs:90, QTs, QJs:75, J9s+, T9s, AJo+, KJo+",
                  borderline: "55:27, 66:78, A3s:42, A6s:70, A7s, A8s:94, K8s:9, Q9s:91, T8s:0, ATo, KTo:53, QJo:42"),
            .init(weightedCore: "77:21, 88:16, 99:14, A9s:48, ATs:19, KTs-KJs:22, KQs:10, QJs:25",
                  borderline: "55:12, 66:14, A8s:6, QJo:6")
        ),
        Matchup(hero: .bb, opener: .btn): (
            .init(weightedCore: "TT:72, JJ+, A5s, AJs:85, AQs+, K3s:58, KQs:94, J7s:93, J8s, J9s:57, T6s:89, T7s, T9s:85, 96s:66, A5o:53, AQo:72, AKo, KQo:67, QTo:64",
                  borderline: "55:21, 66:44, 77:34, 88:36, 99:46, A3s:29, A4s:45, A7s:12, A8s:11, A9s:7, K2s:9, K4s:6, K5s:11, K6s:41, K9s:0, KTs:41, KJs:42, Q6s:7, Q7s:19, Q8s:41, Q9s:17, J4s:12, J5s:23, J6s:15, T8s:46, 97s:42, 98s:20, 86s:0, 87s:15, 76s:7, 65s:0, 53s:18, 54s:23, 43s:42, A4o:12, A6o:14, A7o:6, A9o:29, AJo:26, K9o:7, KTo:26, KJo:36, QJo:31, J9o:36, JTo:20, T9o:9"),
            .init(weightedCore: "55:79, 66:56, 77:66, 88:64, 99:54, TT:28, A3s:71, A4s:55, A7s:88, A8s:89, A9s:93, AJs:15, K2s:91, K3s:42, K4s:94, K5s:89, K6s:59, KTs:59, KJs:58, KQs:6, Q6s:93, Q7s:81, Q8s:59, Q9s:83, J5s:76, J6s:85, J7s:7, J9s:43, T8s:54, T9s:15, 96s:34, 97s:58, 98s:80, 87s:85, 76s:93, 53s:82, 54s:77, 43s:58, A7o:94, A9o:71, AJo:74, AQo:28, K9o:93, KTo:74, KJo:64, KQo:33, QTo:36, QJo:69, JTo:80",
                  borderline: "J4s:18, T6s:11, A4o:6, A5o:45, A6o:7, J9o:62, T9o:91")
        ),
        Matchup(hero: .bb, opener: .sb): (
            .init(weightedCore: "77:54, TT+, A3s:62, A4s:89, A5s, AJs+, K9s-KTs:63, KJs+, QTs:59, QJs:95, J2s:56, J3s, J4s:85, JTs:61, T4s-T5s, T9s:56, 95s:59, 76s:90, A3o:76, A6o:51, AQo:90, AKo",
                  borderline: "33:22, 44:30, 55:42, 66:28, 88:36, 99:40, A2s:7, A6s:7, A7s:16, ATs:29, J5s:21, J9s:6, T2s:95, T3s, T6s:6, T8s:33, 97s:6, 98s:37, 65s:23, 54s:20, A2o:84, A4o:42, AJo:36, K6o:50, K7o, K8o:9, K9o:36, KJo:7, KQo:43, Q8o:65, Q9o:33, J8o:61, J9o:47, T7o:6, T8o:91, T9o:13, 97o:6, 98o:9, 76o:48"),
            .init(weightedCore: "33:78, 44:70, 55:58, 66:72, 77:46, 88:64, 99:60, A2s:93, A3s:38, A4s:11, A6s:93, A7s:84, ATs:71, K9s-KTs:37, QTs:41, QJs:5, J2s:44, J4s:15, J5s:79, J9s:94, JTs:39, T6s:94, T8s:67, T9s:44, 95s:41, 97s:94, 98s:63, 76s:10, 65s:77, 54s:80, A3o:23, A4o:58, A6o:49, AJo:64, AQo:10, K8o:91, K9o:64, KJo:93, KQo:57, Q9o:67, J9o:53, T9o:87",
                  borderline: "Q8o:8, J8o:26, T8o:8, 98o:74, 76o:42")
        ),
    ]
}
