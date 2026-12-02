import Foundation

/// Short Dutch sample stories. Used by the DEBUG "Add Sample Story" button, UI-testing mode and tests.
nonisolated enum SampleStories {
    struct Sample: Sendable {
        var title: String
        var text: String
    }

    static let market = Sample(title: "Op de markt", text: """
        Elke zaterdagochtend gaat Sanne met haar oma naar de markt. Ze kopen rode tomaten, \
        vers brood en een stukje kaas. De verkoper geeft hun altijd een sinaasappel.

        Na de boodschappen gaan ze in een klein café op het plein zitten. Oma bestelt koffie \
        met melk en Sanne drinkt warme chocolademelk terwijl ze naar de mensen kijken. Thuis belt \
        Sanne haar vader op.
        """)

    static let seaside = Sample(title: "Een dag aan zee", text: """
        Op zondag fietsen Pieter en zijn zus naar het strand. Het waait hard, maar de zon \
        schijnt en de lucht is helder blauw. Ze nemen boterhammen met kaas mee.

        Aan het eind van de middag drinken ze warme chocolademelk in een strandtent. Daarna \
        fietsen ze moe maar tevreden terug naar huis, met de wind in de rug. Dat ze moe zijn, heeft \
        niets te maken met het weer.
        """)

    static let all = [market, seaside]
}
