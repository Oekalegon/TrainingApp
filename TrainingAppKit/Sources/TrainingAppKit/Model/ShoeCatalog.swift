import Foundation
import TrainingCore

/// Brands and models offered when entering a pair of shoes (IOS-145). Only suggestions: any other can be typed.
enum ShoeCatalog {
    /// Models without their version, which is entered apart. Brands without models are still offered.
    private static let models: [String: [String]] = [
        "361°": [],
        "Adidas": ["Adizero Adios", "Adizero Adios Pro", "Adizero Boston", "Adizero Evo SL", "Supernova Rise",
                   "Terrex Agravic", "Terrex Agravic Speed", "Terrex Agravic Speed Ultra", "Terrex Soulstride", "Ultraboost"],
        "Altra": ["Escalante", "Experience Wild", "Lone Peak", "Mont Blanc", "Olympus", "Timp", "Torin"],
        "Anta": [],
        "Arc'teryx": ["Norvan", "Sylan"],
        "Asics": ["Fuji Lite", "Fujispeed", "Gel-Cumulus", "Gel-Kayano", "Gel-Nimbus", "Gel-Trabuco", "GT-2000",
                  "Magic Speed", "Metafuji Trail", "Metaspeed Edge", "Metaspeed Sky", "Novablast", "Superblast", "Trabuco Max"],
        "Brooks": ["Adrenaline GTS", "Caldera", "Cascadia", "Catamount", "Divide", "Ghost", "Glycerin", "Hyperion",
                   "Hyperion Elite"],
        "Craft": ["Endurance Trail", "Kype Pro", "Nordlite"],
        "Diadora": [],
        "Dynafit": ["Alpine", "Ultra Pro"],
        "Evadict": ["MT Cushion", "TR", "XT"],
        "Hoka": ["Arahi", "Bondi", "Challenger", "Cielo X1", "Clifton", "Mach", "Mafate Speed", "Rocket X", "Speedgoat",
                 "Stinson", "Tecton X", "Torrent", "Zinal"],
        "Icebug": ["Arcus", "Järv"],
        "Inov8": ["Mudclaw", "Roclite", "Trailfly", "Trailtalon", "X-Talon"],
        "Kailas": ["Fuga"],
        "Karhu": ["Fusion", "Ikoni"],
        "Kiprun": ["KD500", "KD900", "KD900X", "Kipsummit", "KS500", "KS900", "MT Cushion"],
        "La Sportiva": ["Akasha", "Bushido", "Jackal", "Mutant", "Prodigio"],
        "Li-Ning": [],
        "Merrell": ["Agility Peak", "Long Sky", "Moab", "MTL Adapt"],
        "Mizuno": ["Neo Vista", "Wave Daichi", "Wave Inspire", "Wave Mujin", "Wave Rebellion", "Wave Rider"],
        "Mount to Coast": ["R1", "T1"],
        "New Balance": ["1080", "880", "Fresh Foam X Hierro", "Fresh Foam X More Trail", "FuelCell Rebel",
                        "FuelCell SuperComp Elite", "FuelCell SuperComp Trail"],
        "Nike": ["Alphafly", "Pegasus", "Pegasus Trail", "Structure", "Ultrafly", "Vaporfly", "Vomero", "Wildhorse",
                 "Zegama"],
        "NNormal": ["Kboix", "Kjerag", "Tomir"],
        "Norda": ["001", "005"],
        "On": ["Cloudboom", "Cloudmonster", "Cloudsurfer", "Cloudsurfer Trail", "Cloudultra", "Cloudventure"],
        "Puma": ["Deviate Nitro", "Fast-R Nitro Elite", "Fast-Trac Nitro", "Velocity Nitro", "Voyage Nitro"],
        "Raidlight": [],
        "Reebok": [],
        "Salomon": ["Aero Glide", "Genesis", "S/Lab Genesis", "S/Lab Pulsar", "S/Lab Ultra", "Sense Ride",
                    "Speedcross", "Thundercross", "Ultra Glide", "XA Pro 3D"],
        "Saucony": ["Endorphin Elite", "Endorphin Pro", "Endorphin Speed", "Guide", "Peregrine", "Ride", "Triumph",
                    "Xodus Ultra"],
        "Scarpa": ["Golden Gate", "Ribelle Run", "Spin Infinity", "Spin Planet", "Spin Ultra"],
        "Speedland": [],
        "The North Face": ["Altamesa", "Summit Vectiv Pro", "Vectiv Enduris"],
        "Topo Athletic": ["MTN Racer", "Phantom", "Ultraventure"],
        "Tracksmith": [],
        "Under Armour": [],
        "Vivobarefoot": ["Primus Trail"],
        "VJ": ["Irock", "MAXx", "Spark", "Ultra"],
        "Xero": ["Mesa Trail"],
        "Xtep": [],
    ]

    /// The values to offer while `text` is being typed: those starting with it, then those with a later word
    /// starting with it, ignoring capitals and accents. Nothing for no text, or once it is one of the values.
    static func completions(of text: String, in values: [String], limit: Int = 5) -> [String] {
        func folded(_ string: String) -> String { string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let typed = folded(text.trimmingCharacters(in: .whitespaces))
        guard !typed.isEmpty, !values.contains(text) else { return [] }
        let starting = values.filter { folded($0).hasPrefix(typed) }
        let later = values.filter { value in
            !starting.contains(value) && folded(value).split { " -/".contains($0) }.contains { $0.hasPrefix(typed) }
        }
        return Array((starting + later).prefix(limit))
    }

    /// The known brands and the athlete's own, alphabetically.
    static func brands(own shoes: [Shoe]) -> [String] {
        sorted(Array(models.keys) + shoes.map(\.brand))
    }

    /// The known models of `brand`, however its capitals are typed, and the athlete's own of that brand.
    static func models(of brand: String, own shoes: [Shoe]) -> [String] {
        let brand = brand.trimmingCharacters(in: .whitespaces)
        func matches(_ other: String) -> Bool { other.caseInsensitiveCompare(brand) == .orderedSame }
        return sorted(models.filter { matches($0.key) }.flatMap(\.value) + shoes.filter { matches($0.brand) }.map(\.model))
    }

    /// Without blanks and repeats that differ only in capitals; the first spelling wins.
    private static func sorted(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
