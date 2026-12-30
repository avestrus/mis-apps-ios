import SwiftUI
import UIKit

/// Símbolo y color elegidos para los eventos con un mismo título.
struct EventLook: Codable, Hashable {
    var symbol = ""
    var color: RGBA?
}

enum EventIcon {
    static func key(_ title: String) -> String {
        title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es")).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// El primer grupo con una palabra que coincida decide el símbolo.
    /// Las palabras cortas deben coincidir enteras; las largas, solo al principio.
    private static let rules: [(String, [String])] = [
        ("birthday.cake.fill", ["cumple", "birthday", "aniversario"]),
        ("airplane", ["vuelo", "flight", "flying", "avion", "aeropuerto", "airport", "vuelta", "salgo", "viaje", "trip"]),
        ("tram.fill", ["tren", "train", "renfe", "metro", "tranvia", "ave"]),
        ("car.fill", ["coche", "taxi", "uber", "taller", "itv", "conducir", "parking"]),
        ("bed.double.fill", ["hotel", "dormir", "siesta", "airbnb", "check"]),
        ("cross.case.fill", ["guardia", "urgencias", "hospital"]),
        ("scissors", ["quirofano", "cirugia", "peluqueria", "peluquero", "barberia"]),
        ("cross.fill", ["consulta", "medico", "doctor", "doctora", "clinica", "paciente", "fisio", "analitica", "revision"]),
        ("mouth.fill", ["dentista", "maxilo", "ortodoncia"]),
        ("pills.fill", ["farmacia", "pastilla", "medicacion", "vacuna"]),
        ("dumbbell.fill", ["entreno", "entrenamiento", "gimnasio", "gym", "pesas", "crossfit", "workout"]),
        ("figure.run", ["correr", "running", "carrera", "maraton"]),
        ("figure.walk", ["paseo", "caminar", "andar", "senderismo"]),
        ("bicycle", ["bici", "bicicleta", "ciclismo", "spinning"]),
        ("figure.pool.swim", ["nadar", "natacion", "piscina"]),
        ("figure.yoga", ["yoga", "pilates", "meditar", "meditacion"]),
        ("tennis.racket", ["padel", "tenis", "tennis"]),
        ("soccerball", ["futbol", "partido", "football"]),
        ("cup.and.saucer.fill", ["cafe", "desayuno", "desayunar", "brunch", "merienda", "coffee"]),
        ("fork.knife", ["comida", "comer", "cena", "cenar", "almuerzo", "restaurante", "lunch", "dinner", "barbacoa"]),
        ("wineglass.fill", ["copas", "cerveza", "cervezas", "vino", "bar", "fiesta", "party"]),
        ("music.note", ["concierto", "musica", "festival", "ensayo", "concert"]),
        ("film.fill", ["cine", "pelicula", "serie", "movie"]),
        ("theatermasks.fill", ["teatro", "museo", "exposicion", "opera", "museum"]),
        ("graduationcap.fill", ["clase", "curso", "examen", "universidad", "tesis", "doctorado", "colegio", "class", "congreso", "seminario"]),
        ("book.fill", ["estudiar", "leer", "lectura", "libro", "study"]),
        ("video.fill", ["zoom", "meet", "teams", "videollamada", "webinar"]),
        ("phone.fill", ["llamada", "llamar", "call"]),
        ("person.2.fill", ["reunion", "meeting", "entrevista", "sesion", "cita", "quedada"]),
        ("briefcase.fill", ["trabajo", "oficina", "work", "turno", "proyecto", "informe", "entrega", "diseno"]),
        ("cart.fill", ["compra", "comprar", "super", "mercadona", "shopping"]),
        ("shippingbox.fill", ["pedido", "paquete", "envio", "correos", "amazon"]),
        ("eurosign.circle.fill", ["pagar", "pago", "banco", "nomina", "factura", "hacienda", "renta", "alquiler"]),
        ("house.fill", ["casa", "limpiar", "limpieza", "mudanza", "piso"]),
        ("pawprint.fill", ["perro", "gato", "veterinario", "vet"]),
        ("gift.fill", ["regalo", "navidad", "reyes", "nochebuena"]),
        ("heart.fill", ["boda", "wedding", "bautizo", "comunion"]),
        ("beach.umbrella.fill", ["playa", "vacaciones", "holidays", "libre", "beach"]),
    ]

    static func automatic(_ title: String, holiday: Bool = false) -> String {
        let words = key(title).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        for (symbol, keys) in rules where keys.contains(where: { k in words.contains { k.count > 4 ? $0.hasPrefix(k) : $0 == k } }) { return symbol }
        return holiday ? "star.fill" : "calendar"
    }

    static let choices: [String] = (rules.map(\.0) + [
        "star.fill", "calendar", "sun.max.fill", "moon.fill", "alarm.fill", "bell.fill", "flag.fill", "bolt.fill", "flame.fill", "leaf.fill",
        "drop.fill", "stethoscope", "bandage.fill", "syringe.fill", "heart.text.square.fill", "brain.head.profile", "eye.fill", "ear.fill",
        "bus.fill", "ferry.fill", "fuelpump.fill", "suitcase.fill", "map.fill", "mappin", "tent.fill", "mountain.2.fill", "camera.fill",
        "gamecontroller.fill", "paintbrush.fill", "pencil", "doc.text.fill", "folder.fill", "envelope.fill", "laptopcomputer", "desktopcomputer",
        "wrench.and.screwdriver.fill", "hammer.fill", "washer.fill", "shower.fill", "tshirt.fill", "bag.fill", "creditcard.fill",
        "figure.and.child.holdinghands", "figure.2", "face.smiling.fill", "hands.clap.fill", "mic.fill", "headphones", "tv.fill", "basketball.fill",
        "figure.hiking", "figure.skiing.downhill", "sportscourt.fill", "trophy.fill", "lightbulb.fill", "key.fill", "lock.fill", "checkmark", "questionmark",
    ]).filter { UIImage(systemName: $0) != nil }
}
