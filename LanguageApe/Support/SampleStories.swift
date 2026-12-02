import Foundation

/// Short sample stories, one per language. Used by the DEBUG "Add Sample Story" button,
/// UI-testing mode and tests.
nonisolated enum SampleStories {
    static func sample(for language: StudyLanguage) -> (title: String, text: String) {
        switch language {
        case .spanish:
            ("Un día en el mercado", """
            Cada sábado por la mañana, María va al mercado con su abuela. Compran tomates rojos, \
            pan recién hecho y un poco de queso. El vendedor siempre les regala una naranja.

            Después de las compras, se sientan en un café pequeño de la plaza. La abuela pide un \
            café con leche y María bebe un chocolate caliente mientras miran a la gente pasar.
            """)
        case .dutch:
            ("Een dag aan zee", """
            Op zondag fietsen Pieter en zijn zus naar het strand. Het waait hard, maar de zon \
            schijnt en de lucht is helder blauw. Ze nemen boterhammen met kaas mee.

            Aan het eind van de middag drinken ze warme chocolademelk in een strandtent. Daarna \
            fietsen ze moe maar tevreden terug naar huis, met de wind in de rug.
            """)
        case .japanese:
            ("公園の朝", """
            毎朝、私は近くの公園を散歩します。公園には大きな桜の木があって、春になるととてもきれいです。\
            犬と散歩している人もたくさんいます。

            散歩のあと、駅の前のパン屋で朝ごはんを買います。焼きたてのパンはとてもおいしいです。\
            それから電車に乗って会社へ行きます。
            """)
        }
    }
}
