# Wording and domains for generated pages. Languages without an entry fall back to English; the
# country only changes the top-level domain, so any ISO alpha-2 code works.
module Serp
  module Lexicon
    BRANDS = %w[
      pinegrove brightpath northwind cedarworks bluelantern openatlas quietharbor redkite
      stonebridge maplewood nimbusly harvestlane copperfield ironleaf silverpine tidewater
      lumenhub driftwood fernhill goldcrest wildmeadow oakridge swiftbrook amberfield
      clearview morningstar highmoor riverbend sunnyvale thornbury willowbank everpine
    ].freeze

    PATHS = %w[guides articles blog reviews learn resources topics compare news wiki].freeze

    TLDS = { "gb" => "co.uk", "mx" => "com.mx", "br" => "com.br", "au" => "com.au", "us" => "com" }.freeze

    WORDING = {
      "en" => {
        title_patterns: [
          "%{q}: the complete guide", "Best %{q} in 2026", "What is %{q}? Everything you need to know",
          "%{q} explained", "How to choose %{q}", "%{q} - reviews and comparisons", "Top 10 facts about %{q}",
          "%{q} for beginners", "The ultimate %{q} checklist", "%{q}: tips from experts"
        ],
        snippets: [
          "Everything about %{q} in one place, updated this week.",
          "Compare options for %{q} and read honest reviews from real people.",
          "A short introduction to %{q}, with examples, tips and common mistakes.",
          "Learn how %{q} works, who it is for and what to look at before you decide.",
          "Our editors tested %{q} for thirty days; here is what we found.",
          "Step-by-step help with %{q}, from the basics to advanced techniques.",
          "Frequently asked questions about %{q}, answered by specialists."
        ],
        questions: [ "What is %{q}?", "How does %{q} work?", "Is %{q} worth it?", "How much does %{q} cost?", "Who invented %{q}?", "Why is %{q} popular?" ],
        answers: [ "%{q} is a topic many people search for; the short answer depends on your goals.", "Most guides agree that %{q} is best approached step by step." ],
        related: [ "%{q} near me", "best %{q}", "%{q} for beginners", "%{q} price", "%{q} vs alternatives", "%{q} reviews", "cheap %{q}", "%{q} guide", "how to use %{q}", "%{q} tips" ],
        ad_titles: [ "Shop %{q} online", "%{q} - free shipping", "Save on %{q} today", "Official %{q} store" ],
        ad_descriptions: [ "Order now and get 20% off your first purchase.", "Trusted by thousands of customers. Fast delivery." ],
        results: "About %{count} results", count_only: "%{count} results", seconds: "(%{seconds} seconds)", ad: "Ad", sponsored: "Sponsored",
        people_also_ask: "People also ask", related_searches: "Related searches", next: "Next", delimiter: ","
      },
      "es" => {
        title_patterns: [
          "%{q}: la guía completa", "Los mejores %{q} de 2026", "¿Qué es %{q}? Todo lo que necesitas saber",
          "%{q} explicado", "Cómo elegir %{q}", "%{q}: opiniones y comparativas", "10 datos sobre %{q}",
          "%{q} para principiantes", "La lista definitiva de %{q}", "%{q}: consejos de expertos"
        ],
        snippets: [
          "Todo sobre %{q} en un solo lugar, actualizado esta semana.",
          "Compara opciones de %{q} y lee opiniones sinceras de personas reales.",
          "Una breve introducción a %{q}, con ejemplos, consejos y errores comunes.",
          "Descubre cómo funciona %{q}, para quién es y qué mirar antes de decidir.",
          "Nuestros editores probaron %{q} durante treinta días; esto es lo que encontramos.",
          "Ayuda paso a paso con %{q}, desde lo básico hasta técnicas avanzadas.",
          "Preguntas frecuentes sobre %{q}, respondidas por especialistas."
        ],
        questions: [ "¿Qué es %{q}?", "¿Cómo funciona %{q}?", "¿Vale la pena %{q}?", "¿Cuánto cuesta %{q}?", "¿Quién inventó %{q}?", "¿Por qué es popular %{q}?" ],
        answers: [ "%{q} es un tema muy buscado; la respuesta corta depende de tus objetivos.", "La mayoría de las guías coinciden en abordar %{q} paso a paso." ],
        related: [ "%{q} cerca de mí", "mejor %{q}", "%{q} para principiantes", "precio de %{q}", "%{q} frente a alternativas", "opiniones de %{q}", "%{q} barato", "guía de %{q}", "cómo usar %{q}", "consejos de %{q}" ],
        ad_titles: [ "Compra %{q} en línea", "%{q} - envío gratis", "Ahorra en %{q} hoy", "Tienda oficial de %{q}" ],
        ad_descriptions: [ "Pide ahora y obtén un 20 % de descuento en tu primera compra.", "Miles de clientes satisfechos. Entrega rápida." ],
        results: "Aproximadamente %{count} resultados", count_only: "%{count} resultados", seconds: "(%{seconds} segundos)", ad: "Anuncio", sponsored: "Patrocinado",
        people_also_ask: "Otras preguntas de los usuarios", related_searches: "Búsquedas relacionadas", next: "Siguiente", delimiter: "."
      }
    }.freeze

    def self.wording(language)
      WORDING.fetch(language.to_s.split("-").first) { WORDING.fetch("en") }
    end

    def self.tld(country)
      TLDS.fetch(country.to_s.downcase, country.to_s.downcase)
    end
  end
end
