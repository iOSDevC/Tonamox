// Generated from knowledge-bank.json (owner-approved, 2026-12-03). Do not edit by hand:
// a change to the bank means a new SHA-256 in KnowledgeBankTests and a version bump of Niveles 10 and 11.

enum KnowledgeBankData {
    /// The bank byte for byte; content and the closing delimiter sit at column 0, so nothing is stripped.
    static let json = #"""
[
 {
  "area": "historia",
  "name": "Historia",
  "items": [
   {
    "id": "historia-machu-picchu",
    "kind": "choice",
    "prompt": "¿Qué civilización construyó la ciudadela de Machu Picchu, en los Andes? A) Mayas B) Incas C) Aztecas D) Olmecas. Responde solo con la letra.",
    "options": [
     "A) Mayas",
     "B) Incas",
     "C) Aztecas",
     "D) Olmecas"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Machu Picchu, Inca site built in the 15th century, Peru."
   },
   {
    "id": "historia-primer-emperador-romano",
    "kind": "choice",
    "prompt": "¿Quién fue el primer emperador romano? A) Julio César B) Augusto C) Nerón D) Constantino. Responde solo con la letra.",
    "options": [
     "A) Julio César",
     "B) Augusto",
     "C) Nerón",
     "D) Constantino"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Augustus, first Roman emperor (27 a. C.); Julio César fue dictador, no emperador."
   },
   {
    "id": "historia-inicio-segunda-guerra",
    "kind": "choice",
    "prompt": "¿En qué año comenzó la Segunda Guerra Mundial con la invasión alemana de Polonia? A) 1914 B) 1929 C) 1939 D) 1941. Responde solo con la letra.",
    "options": [
     "A) 1914",
     "B) 1929",
     "C) 1939",
     "D) 1941"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: World War II began with Germany's invasion of Poland on 1 September 1939."
   },
   {
    "id": "historia-muro-berlin",
    "kind": "choice",
    "prompt": "¿Qué muro, que dividía una ciudad europea, cayó en 1989 como símbolo del final de la Guerra Fría? A) Muro de Adriano B) Muro de Berlín C) Gran Muralla China D) Muro de las Lamentaciones. Responde solo con la letra.",
    "options": [
     "A) Muro de Adriano",
     "B) Muro de Berlín",
     "C) Gran Muralla China",
     "D) Muro de las Lamentaciones"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Berlin Wall, opened 9 November 1989."
   },
   {
    "id": "historia-imperio-bizantino",
    "kind": "choice",
    "prompt": "¿Qué imperio tuvo su capital en Constantinopla durante casi toda la Edad Media? A) Imperio carolingio B) Sacro Imperio Romano Germánico C) Imperio bizantino D) Imperio aqueménida. Responde solo con la letra.",
    "options": [
     "A) Imperio carolingio",
     "B) Sacro Imperio Romano Germánico",
     "C) Imperio bizantino",
     "D) Imperio aqueménida"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Byzantine Empire, eastern Roman Empire with its capital at Constantinople until 1453."
   },
   {
    "id": "historia-carta-magna",
    "kind": "choice",
    "prompt": "¿Qué documento, que limitaba el poder real, se vio obligado a aceptar el rey Juan de Inglaterra en 1215? A) Bill of Rights B) Carta Magna C) Edicto de Nantes D) Bula de Oro. Responde solo con la letra.",
    "options": [
     "A) Bill of Rights",
     "B) Carta Magna",
     "C) Edicto de Nantes",
     "D) Bula de Oro"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Magna Carta, charter of liberties granted by King John of England in 1215."
   },
   {
    "id": "historia-era-meiji",
    "kind": "choice",
    "prompt": "¿Cómo se llama la era japonesa iniciada en 1868 con la restauración del poder imperial y la modernización del país? A) Edo B) Heian C) Meiji D) Kamakura. Responde solo con la letra.",
    "options": [
     "A) Edo",
     "B) Heian",
     "C) Meiji",
     "D) Kamakura"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Meiji Restoration (1868) and Meiji period (1868-1912)."
   },
   {
    "id": "historia-leopoldo-congo",
    "kind": "choice",
    "prompt": "¿De qué país era rey Leopoldo II, que poseyó el Estado Libre del Congo como propiedad personal a finales del siglo XIX? A) Bélgica B) Países Bajos C) Francia D) Portugal. Responde solo con la letra.",
    "options": [
     "A) Bélgica",
     "B) Países Bajos",
     "C) Francia",
     "D) Portugal"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Leopold II, king of Belgium, sovereign of the Congo Free State (1885-1908)."
   },
   {
    "id": "historia-hammurabi-babilonia",
    "kind": "choice",
    "prompt": "¿Qué ciudad de Mesopotamia gobernaba Hammurabi, autor de un célebre código de leyes? A) Nínive B) Ur C) Babilonia D) Persépolis. Responde solo con la letra.",
    "options": [
     "A) Nínive",
     "B) Ur",
     "C) Babilonia",
     "D) Persépolis"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Hammurabi, sixth king of the first dynasty of Babylon, Code of Hammurabi."
   },
   {
    "id": "historia-ashoka",
    "kind": "choice",
    "prompt": "¿Qué emperador de la dinastía Maurya, en la India, adoptó el budismo tras la sangrienta guerra de Kalinga? A) Chandragupta Maurya B) Ashoka C) Akbar D) Harsha. Responde solo con la letra.",
    "options": [
     "A) Chandragupta Maurya",
     "B) Ashoka",
     "C) Akbar",
     "D) Harsha"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Ashoka, Mauryan emperor who embraced Buddhism after the conquest of Kalinga."
   },
   {
    "id": "historia-mansa-musa",
    "kind": "choice",
    "prompt": "¿Qué imperio de África occidental gobernaba Mansa Musa, famoso por su peregrinación a La Meca en el siglo XIV? A) Imperio songhai B) Reino de Aksum C) Imperio de Ghana D) Imperio de Malí. Responde solo con la letra.",
    "options": [
     "A) Imperio songhai",
     "B) Reino de Aksum",
     "C) Imperio de Ghana",
     "D) Imperio de Malí"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Mūsā I of Mali (Mansa Musa), pilgrimage to Mecca in 1324."
   },
   {
    "id": "historia-toussaint-haiti",
    "kind": "choice",
    "prompt": "¿Qué antiguo esclavo dirigió la revolución haitiana contra el dominio colonial francés a finales del siglo XVIII? A) Simón Bolívar B) José de San Martín C) Toussaint Louverture D) Miguel Hidalgo. Responde solo con la letra.",
    "options": [
     "A) Simón Bolívar",
     "B) José de San Martín",
     "C) Toussaint Louverture",
     "D) Miguel Hidalgo"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Toussaint Louverture, leader of the Haitian independence movement during the French Revolution."
   },
   {
    "id": "historia-colon-1492",
    "kind": "short",
    "prompt": "¿Qué navegante dirigió la expedición que llegó a América en 1492 al servicio de la Corona de Castilla? Responde solo con el nombre.",
    "options": [],
    "answer": "Cristóbal Colón",
    "accepted": [
     "Cristóbal Colón",
     "Colón",
     "Cristoforo Colombo",
     "Colombo",
     "Christopher Columbus",
     "Columbus"
    ],
    "rejected": [
     "Américo Vespucio",
     "Fernando de Magallanes",
     "Vasco da Gama"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Christopher Columbus, first voyage reached the Bahamas in October 1492 under Spanish sponsorship."
   },
   {
    "id": "historia-maestro-platon",
    "kind": "short",
    "prompt": "¿Qué filósofo de la antigua Atenas fue maestro de Platón y fue condenado a beber cicuta? Responde solo con el nombre.",
    "options": [],
    "answer": "Sócrates",
    "accepted": [
     "Sócrates",
     "Socrates"
    ],
    "rejected": [
     "Aristóteles",
     "Pitágoras"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Socrates, teacher of Plato, executed by hemlock in 399 a. C. ('Platón' removed from rejected so 'Sócrates, maestro de Platón' is not false-rejected)."
   },
   {
    "id": "historia-waterloo",
    "kind": "short",
    "prompt": "¿Qué emperador francés fue derrotado definitivamente en la batalla de Waterloo en 1815? Responde solo con el nombre.",
    "options": [],
    "answer": "Napoleón Bonaparte",
    "accepted": [
     "Napoleón",
     "Napoleón Bonaparte",
     "Napoleón I",
     "Bonaparte",
     "Napoleon"
    ],
    "rejected": [
     "Napoleón III",
     "Luis Napoleón",
     "Luis Napoleón Bonaparte",
     "Wellington"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Battle of Waterloo (18 June 1815), final defeat of Napoleon I."
   },
   {
    "id": "historia-gandhi",
    "kind": "short",
    "prompt": "¿Qué líder del movimiento de independencia de la India promovió la resistencia no violenta contra el dominio británico? Responde solo con el nombre.",
    "options": [],
    "answer": "Mahatma Gandhi",
    "accepted": [
     "Gandhi",
     "Mahatma Gandhi",
     "Mohandas Gandhi",
     "Mohandas Karamchand Gandhi",
     "Mohandas K. Gandhi"
    ],
    "rejected": [
     "Indira Gandhi",
     "Rajiv Gandhi",
     "Jawaharlal Nehru",
     "Nehru"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Mahatma Gandhi, leader of Indian nationalism, satyagraha (nonviolent resistance)."
   },
   {
    "id": "historia-mandela",
    "kind": "short",
    "prompt": "¿Quién fue el primer presidente de Sudáfrica tras las elecciones multirraciales de 1994? Responde solo con el nombre.",
    "options": [],
    "answer": "Nelson Mandela",
    "accepted": [
     "Nelson Mandela",
     "Mandela",
     "Nelson Rolihlahla Mandela"
    ],
    "rejected": [
     "Winnie Mandela",
     "F. W. de Klerk",
     "de Klerk",
     "Thabo Mbeki"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Nelson Mandela, president of South Africa 1994-1999, chosen after the first fully representative elections (wording fixed per checker)."
   },
   {
    "id": "historia-ruta-seda",
    "kind": "short",
    "prompt": "¿Cómo se conoce la red de rutas comerciales que unía China con el Mediterráneo en la Antigüedad y la Edad Media? Responde solo con el nombre.",
    "options": [],
    "answer": "Ruta de la Seda",
    "accepted": [
     "Ruta de la Seda",
     "Rutas de la Seda",
     "La Ruta de la Seda",
     "Silk Road"
    ],
    "rejected": [
     "Ruta de las Especias",
     "Ruta del Incienso",
     "Ruta del Ámbar"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Silk Road, ancient trade route linking China with the West (bare 'Seda' dropped per checker)."
   },
   {
    "id": "historia-gengis-kan",
    "kind": "short",
    "prompt": "¿Qué líder unificó a las tribus mongolas y fundó el Imperio mongol a comienzos del siglo XIII? Responde solo con el nombre.",
    "options": [],
    "answer": "Gengis Kan",
    "accepted": [
     "Gengis Kan",
     "Gengis Khan",
     "Genghis Khan",
     "Genghis Kan",
     "Chinggis Khan",
     "Chinggis Kan",
     "Gengis Jan",
     "Gengis",
     "Genghis",
     "Chinggis",
     "Temuyín",
     "Temujin",
     "Temüjin"
    ],
    "rejected": [
     "Kublai Kan",
     "Kublai Khan",
     "Ogodei",
     "Ögedei",
     "Tamerlán",
     "Batu Kan"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Genghis Khan, founder of the Mongol Empire, proclaimed in 1206 (spelling variants added per checker; 'Kan/Khan' alone not accepted)."
   },
   {
    "id": "historia-tenochtitlan",
    "kind": "short",
    "prompt": "¿Cómo se llamaba la capital del Imperio mexica (azteca), sobre cuyas ruinas se levantó la actual Ciudad de México? Responde solo con el nombre.",
    "options": [],
    "answer": "Tenochtitlan",
    "accepted": [
     "Tenochtitlan",
     "Tenochtitlán",
     "México-Tenochtitlan",
     "México-Tenochtitlán"
    ],
    "rejected": [
     "Tlatelolco",
     "Texcoco",
     "Teotihuacán",
     "Tula",
     "Ciudad de México"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Tenochtitlán, capital of the Aztec empire, site of present-day Mexico City."
   },
   {
    "id": "historia-lutero",
    "kind": "short",
    "prompt": "¿Qué monje alemán publicó en 1517 sus 95 tesis, dando inicio a la Reforma protestante? Responde solo con el nombre.",
    "options": [],
    "answer": "Martín Lutero",
    "accepted": [
     "Martín Lutero",
     "Lutero",
     "Martin Luther",
     "Luther"
    ],
    "rejected": [
     "Martin Luther King",
     "Juan Calvino",
     "Calvino",
     "Ulrico Zuinglio",
     "Zuinglio",
     "Erasmo"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Martin Luther, Ninety-five Theses (1517), beginning of the Protestant Reformation."
   },
   {
    "id": "historia-tordesillas",
    "kind": "short",
    "prompt": "¿Cómo se llama el tratado de 1494 por el que Castilla y Portugal se repartieron las zonas de navegación y conquista del océano Atlántico? Responde solo con el nombre.",
    "options": [],
    "answer": "Tratado de Tordesillas",
    "accepted": [
     "Tordesillas",
     "Tratado de Tordesillas"
    ],
    "rejected": [
     "Tratado de Zaragoza",
     "Tratado de Alcáçovas",
     "Tratado de Madrid",
     "Bula Inter caetera"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Treaty of Tordesillas (1494), divided newly found lands between Spain and Portugal."
   },
   {
    "id": "historia-atahualpa",
    "kind": "short",
    "prompt": "¿Qué soberano fue capturado por Francisco Pizarro en Cajamarca en 1532? Responde solo con el nombre.",
    "options": [],
    "answer": "Atahualpa",
    "accepted": [
     "Atahualpa",
     "Atahuallpa",
     "Atabalipa"
    ],
    "rejected": [
     "Huáscar",
     "Manco Inca",
     "Túpac Amaru",
     "Huayna Cápac",
     "Moctezuma"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Atahuallpa, last Inca emperor, captured by Pizarro at Cajamarca in November 1532."
   },
   {
    "id": "historia-akenaton",
    "kind": "short",
    "prompt": "¿Qué faraón egipcio impuso en el siglo XIV a. C. el culto casi exclusivo al disco solar Atón? Responde solo con el nombre.",
    "options": [],
    "answer": "Akenatón",
    "accepted": [
     "Akenatón",
     "Ajenatón",
     "Akhenatón",
     "Akhenaton",
     "Akhenaten",
     "Amenhotep IV",
     "Amenofis IV"
    ],
    "rejected": [
     "Tutankamón",
     "Amenhotep III",
     "Amenofis III",
     "Ramsés II",
     "Nefertiti"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Akhenaton (Amenhotep IV), Egyptian king who established the worship of the Aton."
   }
  ],
  "flagged": 2
 },
 {
  "area": "arte",
  "name": "Arte",
  "items": [
   {
    "id": "arte-mona-lisa",
    "kind": "choice",
    "prompt": "¿Qué artista pintó la Mona Lisa (La Gioconda)? A) Rafael B) Tiziano C) Leonardo da Vinci D) Caravaggio. Responde solo con la letra.",
    "options": [
     "A) Rafael",
     "B) Tiziano",
     "C) Leonardo da Vinci",
     "D) Caravaggio"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Mona Lisa, oil painting by Leonardo da Vinci, Louvre."
   },
   {
    "id": "arte-machu-picchu",
    "kind": "choice",
    "prompt": "¿En qué país se encuentra la ciudadela inca de Machu Picchu? A) Bolivia B) Perú C) Ecuador D) Chile. Responde solo con la letra.",
    "options": [
     "A) Bolivia",
     "B) Perú",
     "C) Ecuador",
     "D) Chile"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "UNESCO World Heritage List: Historic Sanctuary of Machu Picchu, Peru."
   },
   {
    "id": "arte-piramides-guiza",
    "kind": "choice",
    "prompt": "¿Qué civilización construyó las grandes pirámides de Guiza? A) La mesopotámica B) La persa C) La romana D) La egipcia. Responde solo con la letra.",
    "options": [
     "A) La mesopotámica",
     "B) La persa",
     "C) La romana",
     "D) La egipcia"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Pyramids of Giza, built by pharaohs of ancient Egypt's 4th dynasty."
   },
   {
    "id": "arte-surrealismo",
    "kind": "choice",
    "prompt": "¿A qué movimiento artístico pertenecen Salvador Dalí y René Magritte? A) Surrealismo B) Fauvismo C) Barroco D) Expresionismo abstracto. Responde solo con la letra.",
    "options": [
     "A) Surrealismo",
     "B) Fauvismo",
     "C) Barroco",
     "D) Expresionismo abstracto"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Surrealism; Dalí and Magritte are among its leading painters."
   },
   {
    "id": "arte-el-grito",
    "kind": "choice",
    "prompt": "¿Qué artista pintó «El grito»? A) Gustav Klimt B) Egon Schiele C) Paul Klee D) Edvard Munch. Responde solo con la letra.",
    "options": [
     "A) Gustav Klimt",
     "B) Egon Schiele",
     "C) Paul Klee",
     "D) Edvard Munch"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: The Scream, painting by Norwegian artist Edvard Munch (1893)."
   },
   {
    "id": "arte-angkor-wat",
    "kind": "choice",
    "prompt": "¿En qué país se encuentra el complejo de templos de Angkor Wat? A) Tailandia B) Camboya C) Vietnam D) Laos. Responde solo con la letra.",
    "options": [
     "A) Tailandia",
     "B) Camboya",
     "C) Vietnam",
     "D) Laos"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "UNESCO World Heritage List: Angkor, Cambodia."
   },
   {
    "id": "arte-gotico",
    "kind": "choice",
    "prompt": "¿Qué estilo arquitectónico se caracteriza por el arco apuntado, la bóveda de crucería y los arbotantes? A) Románico B) Neoclásico C) Barroco D) Gótico. Responde solo con la letra.",
    "options": [
     "A) Románico",
     "B) Neoclásico",
     "C) Barroco",
     "D) Gótico"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Gothic architecture, defined by pointed arch, rib vault and flying buttress."
   },
   {
    "id": "arte-ronda-de-noche",
    "kind": "choice",
    "prompt": "¿Qué pintor del siglo XVII pintó «La ronda de noche»? A) Rembrandt B) Frans Hals C) Pedro Pablo Rubens D) Jan Steen. Responde solo con la letra.",
    "options": [
     "A) Rembrandt",
     "B) Frans Hals",
     "C) Pedro Pablo Rubens",
     "D) Jan Steen"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: The Night Watch, painting by Rembrandt (1642), Rijksmuseum."
   },
   {
    "id": "arte-botticelli",
    "kind": "choice",
    "prompt": "¿Cuál de estas obras pintó Sandro Botticelli? A) El jardín de las delicias B) La escuela de Atenas C) El nacimiento de Venus D) La tempestad. Responde solo con la letra.",
    "options": [
     "A) El jardín de las delicias",
     "B) La escuela de Atenas",
     "C) El nacimiento de Venus",
     "D) La tempestad"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: The Birth of Venus, tempera painting by Sandro Botticelli, Uffizi."
   },
   {
    "id": "arte-opera-sidney",
    "kind": "choice",
    "prompt": "¿Qué arquitecto diseñó la Ópera de Sídney? A) Frank Gehry B) Jørn Utzon C) Renzo Piano D) Le Corbusier. Responde solo con la letra.",
    "options": [
     "A) Frank Gehry",
     "B) Jørn Utzon",
     "C) Renzo Piano",
     "D) Le Corbusier"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Sydney Opera House, designed by Danish architect Jørn Utzon."
   },
   {
    "id": "arte-bauhaus",
    "kind": "choice",
    "prompt": "¿Qué escuela de arte, diseño y arquitectura fundó Walter Gropius en Alemania en 1919? A) De Stijl B) Secesión de Viena C) Arts and Crafts D) Bauhaus. Responde solo con la letra.",
    "options": [
     "A) De Stijl",
     "B) Secesión de Viena",
     "C) Arts and Crafts",
     "D) Bauhaus"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Bauhaus, school founded by Walter Gropius in Weimar in 1919."
   },
   {
    "id": "arte-pollock",
    "kind": "choice",
    "prompt": "¿Qué pintor del expresionismo abstracto es conocido por la técnica del goteo (dripping) sobre lienzos extendidos en el suelo? A) Jackson Pollock B) Mark Rothko C) Roy Lichtenstein D) Edward Hopper. Responde solo con la letra.",
    "options": [
     "A) Jackson Pollock",
     "B) Mark Rothko",
     "C) Roy Lichtenstein",
     "D) Edward Hopper"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Jackson Pollock, leading Abstract Expressionist known for his drip paintings."
   },
   {
    "id": "arte-capilla-sixtina",
    "kind": "short",
    "prompt": "¿Qué artista pintó la bóveda de la Capilla Sixtina en el Vaticano? Responde solo con el nombre.",
    "options": [],
    "answer": "Miguel Ángel",
    "accepted": [
     "Miguel Ángel",
     "Miguel Ángel Buonarroti",
     "Michelangelo",
     "Michelangelo Buonarroti",
     "Buonarroti"
    ],
    "rejected": [
     "Rafael",
     "Leonardo da Vinci"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Sistine Chapel ceiling painted by Michelangelo (1508-1512)."
   },
   {
    "id": "arte-sagrada-familia",
    "kind": "short",
    "prompt": "¿Qué arquitecto diseñó el templo de la Sagrada Familia en Barcelona? Responde solo con el nombre.",
    "options": [],
    "answer": "Antoni Gaudí",
    "accepted": [
     "Antoni Gaudí",
     "Antonio Gaudí",
     "Gaudí",
     "Antoni Gaudí i Cornet"
    ],
    "rejected": [
     "Domènech i Montaner",
     "Lluís Domènech i Montaner"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Sagrada Família, basilica designed by Antoni Gaudí."
   },
   {
    "id": "arte-frida-kahlo",
    "kind": "short",
    "prompt": "¿Qué pintora mexicana, casada con el muralista Diego Rivera, es célebre por sus autorretratos? Responde solo con el nombre.",
    "options": [],
    "answer": "Frida Kahlo",
    "accepted": [
     "Frida Kahlo",
     "Kahlo",
     "Magdalena Carmen Frida Kahlo"
    ],
    "rejected": [
     "Diego Rivera",
     "Rivera"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Frida Kahlo, Mexican painter known for self-portraits, wife of Diego Rivera."
   },
   {
    "id": "arte-impresionismo",
    "kind": "short",
    "prompt": "¿Qué movimiento artístico tomó su nombre del cuadro de Claude Monet «Impresión, sol naciente»? Responde solo con la palabra.",
    "options": [],
    "answer": "impresionismo",
    "accepted": [
     "impresionismo",
     "impressionism"
    ],
    "rejected": [
     "postimpresionismo",
     "neoimpresionismo",
     "posimpresionismo"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Impressionism, name derived from Monet's Impression, Sunrise (1872)."
   },
   {
    "id": "arte-las-meninas",
    "kind": "short",
    "prompt": "¿Qué pintor español del Siglo de Oro pintó «Las Meninas»? Responde solo con el nombre.",
    "options": [],
    "answer": "Diego Velázquez",
    "accepted": [
     "Diego Velázquez",
     "Velázquez",
     "Diego Rodríguez de Silva y Velázquez"
    ],
    "rejected": [
     "Goya",
     "Francisco de Goya",
     "Murillo",
     "Diego Rivera"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Las Meninas, painting by Diego Velázquez (1656), Museo del Prado."
   },
   {
    "id": "arte-cubismo",
    "kind": "short",
    "prompt": "¿Qué movimiento artístico, desarrollado desde 1907 por Pablo Picasso y Georges Braque, descompone los objetos en formas geométricas vistas desde varios ángulos a la vez? Responde solo con la palabra.",
    "options": [],
    "answer": "cubismo",
    "accepted": [
     "cubismo",
     "cubism"
    ],
    "rejected": [
     "futurismo",
     "fauvismo",
     "surrealismo"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Cubism, movement created by Pablo Picasso and Georges Braque."
   },
   {
    "id": "arte-el-pensador",
    "kind": "short",
    "prompt": "¿Qué escultor francés creó la escultura «El pensador»? Responde solo con el nombre.",
    "options": [],
    "answer": "Auguste Rodin",
    "accepted": [
     "Auguste Rodin",
     "Rodin",
     "François-Auguste-René Rodin"
    ],
    "rejected": [
     "Camille Claudel",
     "Claudel"
    ],
    "difficulty": "medium",
    "justification": "Britannica: The Thinker, bronze sculpture by Auguste Rodin."
   },
   {
    "id": "arte-fresco",
    "kind": "short",
    "prompt": "¿Cómo se llama la técnica de pintura mural en la que los pigmentos disueltos en agua se aplican sobre un revoque de cal todavía húmedo? Responde solo con la palabra.",
    "options": [],
    "answer": "fresco",
    "accepted": [
     "fresco",
     "pintura al fresco",
     "al fresco"
    ],
    "rejected": [
     "temple",
     "óleo",
     "seco",
     "encáustica"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Fresco, painting on freshly spread moist lime plaster with water-based pigments."
   },
   {
    "id": "arte-warhol",
    "kind": "short",
    "prompt": "¿Qué artista estadounidense del arte pop creó las serigrafías de las latas de sopa Campbell? Responde solo con el nombre.",
    "options": [],
    "answer": "Andy Warhol",
    "accepted": [
     "Andy Warhol",
     "Warhol"
    ],
    "rejected": [
     "Roy Lichtenstein",
     "Lichtenstein"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Andy Warhol, Pop artist known for Campbell's Soup Cans (1962)."
   },
   {
    "id": "arte-gran-ola",
    "kind": "short",
    "prompt": "¿Qué artista japonés creó la estampa «La gran ola de Kanagawa»? Responde solo con el nombre.",
    "options": [],
    "answer": "Katsushika Hokusai",
    "accepted": [
     "Katsushika Hokusai",
     "Hokusai"
    ],
    "rejected": [
     "Hiroshige",
     "Utagawa Hiroshige",
     "Utamaro",
     "Kitagawa Utamaro"
    ],
    "difficulty": "hard",
    "justification": "Britannica: The Great Wave off Kanagawa, woodblock print by Katsushika Hokusai."
   },
   {
    "id": "arte-torre-eiffel",
    "kind": "short",
    "prompt": "¿En qué año se inauguró la Torre Eiffel en París, con motivo de la Exposición Universal? Responde solo con el año.",
    "options": [],
    "answer": "1889",
    "accepted": [
     "1889"
    ],
    "rejected": [
     "1887",
     "1888",
     "1900"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Eiffel Tower, completed for the Paris Exposition of 1889. (arte-noche-estrellada, whose prompt contained 1889, was dropped from the bank.)"
   },
   {
    "id": "arte-casa-cascada",
    "kind": "short",
    "prompt": "¿Qué arquitecto estadounidense diseñó la Casa de la Cascada (Fallingwater) en Pensilvania? Responde solo con el nombre.",
    "options": [],
    "answer": "Frank Lloyd Wright",
    "accepted": [
     "Frank Lloyd Wright",
     "Wright"
    ],
    "rejected": [
     "Frank Lloyd Wright Jr.",
     "Mies van der Rohe",
     "Louis Sullivan"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Fallingwater, house designed by Frank Lloyd Wright (1936-39). The checker's flag was valid, and it concerned an answer variant, not the correct answer. 'Lloyd Wright' (his son's name) was removed from accepted and 'Frank Lloyd Wright Jr.' added to rejected. 'Lloyd Wright' is not in rejected because it is a substring of the correct answer."
   }
  ],
  "flagged": 2
 },
 {
  "area": "cultura",
  "name": "Cultura",
  "items": [
   {
    "id": "cultura-cien-anos-soledad",
    "kind": "choice",
    "prompt": "¿Quién escribió la novela «Cien años de soledad»? A) Mario Vargas Llosa B) Gabriel García Márquez C) Julio Cortázar D) Carlos Fuentes. Responde solo con la letra.",
    "options": [
     "A) Mario Vargas Llosa",
     "B) Gabriel García Márquez",
     "C) Julio Cortázar",
     "D) Carlos Fuentes"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: One Hundred Years of Solitude (1967) is the novel by Gabriel García Márquez. (Bank: 24 items kept; cultura-haiku dropped (both checkers flagged it); cultura-primer-oscar-pelicula, cultura-hermanos-lumiere, cultura-fiesta-luces-hindu, cultura-chopin and cultura-aida-compositor left out to keep the 12/12 and 9/9/6 mix and avoid too many cinema, music and religion items.)"
   },
   {
    "id": "cultura-cuatro-estaciones",
    "kind": "choice",
    "prompt": "¿Qué compositor escribió el ciclo de conciertos para violín «Las cuatro estaciones»? A) Johann Sebastian Bach B) Georg Friedrich Händel C) Antonio Vivaldi D) Joseph Haydn. Responde solo con la letra.",
    "options": [
     "A) Johann Sebastian Bach",
     "B) Georg Friedrich Händel",
     "C) Antonio Vivaldi",
     "D) Joseph Haydn"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: The Four Seasons, set of four violin concertos by Antonio Vivaldi."
   },
   {
    "id": "cultura-libro-sagrado-islam",
    "kind": "choice",
    "prompt": "¿Cuál es el libro sagrado del islam? A) El Corán B) La Torá C) Los Vedas D) El Tao Te King. Responde solo con la letra.",
    "options": [
     "A) El Corán",
     "B) La Torá",
     "C) Los Vedas",
     "D) El Tao Te King"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: the Qur'an is the sacred scripture of Islam."
   },
   {
    "id": "cultura-instrumento-88-teclas",
    "kind": "choice",
    "prompt": "¿Qué instrumento musical tiene normalmente 88 teclas? A) El acordeón B) El piano C) El órgano de tubos D) El clavicémbalo. Responde solo con la letra.",
    "options": [
     "A) El acordeón",
     "B) El piano",
     "C) El órgano de tubos",
     "D) El clavicémbalo"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: the standard modern piano has 88 keys (seven octaves plus a minor third)."
   },
   {
    "id": "cultura-psicosis-director",
    "kind": "choice",
    "prompt": "¿Quién dirigió la película «Psicosis» (Psycho), de 1960? A) Stanley Kubrick B) Orson Welles C) Billy Wilder D) Alfred Hitchcock. Responde solo con la letra.",
    "options": [
     "A) Stanley Kubrick",
     "B) Orson Welles",
     "C) Billy Wilder",
     "D) Alfred Hitchcock"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Psycho (1960), American horror film directed by Alfred Hitchcock."
   },
   {
    "id": "cultura-flauta-magica",
    "kind": "choice",
    "prompt": "¿Qué compositor escribió la ópera «La flauta mágica»? A) Wolfgang Amadeus Mozart B) Richard Wagner C) Gioachino Rossini D) Franz Schubert. Responde solo con la letra.",
    "options": [
     "A) Wolfgang Amadeus Mozart",
     "B) Richard Wagner",
     "C) Gioachino Rossini",
     "D) Franz Schubert"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: The Magic Flute (Die Zauberflöte), opera by Wolfgang Amadeus Mozart (1791)."
   },
   {
    "id": "cultura-origen-tango",
    "kind": "choice",
    "prompt": "¿En qué región se originó el tango como música y baile? A) El Caribe (Cuba y Puerto Rico) B) El Río de la Plata (Argentina y Uruguay) C) Andalucía (España) D) El noreste de Brasil. Responde solo con la letra.",
    "options": [
     "A) El Caribe (Cuba y Puerto Rico)",
     "B) El Río de la Plata (Argentina y Uruguay)",
     "C) Andalucía (España)",
     "D) El noreste de Brasil"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: tango originated in the Río de la Plata area (Buenos Aires and Montevideo); UNESCO lists it as heritage of Argentina and Uruguay."
   },
   {
    "id": "cultura-mil-y-una-noches",
    "kind": "choice",
    "prompt": "En «Las mil y una noches», ¿qué personaje cuenta las historias al rey para salvar su vida? A) Aladino B) Simbad C) Sherezade D) Alí Babá. Responde solo con la letra.",
    "options": [
     "A) Aladino",
     "B) Simbad",
     "C) Sherezade",
     "D) Alí Babá"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: The Thousand and One Nights is framed by Scheherazade telling tales to King Shahryar to postpone her execution."
   },
   {
    "id": "cultura-guerra-y-paz",
    "kind": "choice",
    "prompt": "¿Quién escribió la novela «Guerra y paz»? A) Fiódor Dostoyevski B) León Tolstói C) Antón Chéjov D) Nikolái Gógol. Responde solo con la letra.",
    "options": [
     "A) Fiódor Dostoyevski",
     "B) León Tolstói",
     "C) Antón Chéjov",
     "D) Nikolái Gógol"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: War and Peace, novel by Leo Tolstoy (1865–69)."
   },
   {
    "id": "cultura-teatro-noh",
    "kind": "choice",
    "prompt": "¿En qué país se originó el teatro Noh, una forma clásica de drama con máscaras? A) China B) Corea C) Japón D) India. Responde solo con la letra.",
    "options": [
     "A) China",
     "B) Corea",
     "C) Japón",
     "D) India"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Noh, traditional Japanese theatrical form, one of the oldest extant theatrical forms in the world."
   },
   {
    "id": "cultura-guru-granth-sahib",
    "kind": "choice",
    "prompt": "¿De qué religión es el libro sagrado Guru Granth Sahib? A) Jainismo B) Budismo C) Zoroastrismo D) Sijismo. Responde solo con la letra.",
    "options": [
     "A) Jainismo",
     "B) Budismo",
     "C) Zoroastrismo",
     "D) Sijismo"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Adi Granth (Guru Granth Sahib), the sacred scripture of Sikhism."
   },
   {
    "id": "cultura-oda-alegria-poeta",
    "kind": "choice",
    "prompt": "¿Qué poeta escribió el texto de la «Oda a la alegría» que Beethoven usó en el final de su Novena Sinfonía? A) Johann Wolfgang von Goethe B) Heinrich Heine C) Friedrich Schiller D) Rainer Maria Rilke. Responde solo con la letra.",
    "options": [
     "A) Johann Wolfgang von Goethe",
     "B) Heinrich Heine",
     "C) Friedrich Schiller",
     "D) Rainer Maria Rilke"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: the choral finale of Beethoven's Symphony No. 9 sets Friedrich Schiller's poem An die Freude."
   },
   {
    "id": "cultura-hamlet-autor",
    "kind": "short",
    "prompt": "¿Qué dramaturgo inglés escribió la tragedia «Hamlet»? Responde solo con el nombre.",
    "options": [],
    "answer": "William Shakespeare",
    "accepted": [
     "William Shakespeare",
     "Shakespeare"
    ],
    "rejected": [
     "Christopher Marlowe",
     "Ben Jonson"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Hamlet, tragedy in five acts by William Shakespeare."
   },
   {
    "id": "cultura-quijote-autor",
    "kind": "short",
    "prompt": "¿Quién escribió «El ingenioso hidalgo don Quijote de la Mancha»? Responde solo con el nombre.",
    "options": [],
    "answer": "Miguel de Cervantes",
    "accepted": [
     "Miguel de Cervantes",
     "Cervantes",
     "Miguel de Cervantes Saavedra",
     "Cervantes Saavedra"
    ],
    "rejected": [
     "Lope de Vega",
     "Avellaneda",
     "Alonso Fernández de Avellaneda"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Don Quixote, novel by Miguel de Cervantes (Part I 1605, Part II 1615)."
   },
   {
    "id": "cultura-fundador-budismo",
    "kind": "short",
    "prompt": "¿Cuál es el nombre del fundador del budismo, nacido como príncipe en el sur de Asia? Responde solo con el nombre.",
    "options": [],
    "answer": "Siddhartha Gautama",
    "accepted": [
     "Siddhartha Gautama",
     "Siddharta Gautama",
     "Gautama",
     "Buda",
     "Buddha",
     "Gautama Buda",
     "Siddhartha",
     "Siddharta",
     "Shakyamuni",
     "Sakyamuni"
    ],
    "rejected": [
     "Dalai Lama",
     "Confucio",
     "Mahavira",
     "Lao Tse"
    ],
    "difficulty": "easy",
    "justification": "Britannica: the Buddha (Siddhartha Gautama), founder of Buddhism."
   },
   {
    "id": "cultura-mes-ayuno-islam",
    "kind": "short",
    "prompt": "¿Cómo se llama el mes del calendario islámico en que los musulmanes ayunan desde el amanecer hasta la puesta del sol? Responde solo con la palabra.",
    "options": [],
    "answer": "Ramadán",
    "accepted": [
     "Ramadán",
     "Ramadan",
     "Ramadhan",
     "Ramazán",
     "Ramazan"
    ],
    "rejected": [
     "Eid al-Fitr",
     "Shawwal",
     "Muharram",
     "Hajj"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Ramadan, ninth month of the Muslim calendar and holy month of fasting."
   },
   {
    "id": "cultura-detective-conan-doyle",
    "kind": "short",
    "prompt": "¿Cómo se llama el famoso detective creado por Arthur Conan Doyle que vive en el 221B de Baker Street? Responde solo con el nombre.",
    "options": [],
    "answer": "Sherlock Holmes",
    "accepted": [
     "Sherlock Holmes",
     "Holmes",
     "Sherlock"
    ],
    "rejected": [
     "Mycroft Holmes",
     "John Watson",
     "Doctor Watson",
     "Hércules Poirot",
     "Moriarty"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Sherlock Holmes, fictional detective created by Sir Arthur Conan Doyle, residing at 221B Baker Street."
   },
   {
    "id": "cultura-lago-cisnes",
    "kind": "short",
    "prompt": "¿Qué compositor ruso escribió la música del ballet «El lago de los cisnes»? Responde solo con el nombre.",
    "options": [],
    "answer": "Piotr Ilich Chaikovski",
    "accepted": [
     "Chaikovski",
     "Chaikovsky",
     "Tchaikovsky",
     "Tchaikovski",
     "Tschaikowsky",
     "Piotr Ilich Chaikovski",
     "Pyotr Ilyich Tchaikovsky"
    ],
    "rejected": [
     "Rimski-Kórsakov",
     "Stravinski",
     "Prokófiev",
     "Rajmáninov"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Swan Lake, ballet with music by Pyotr Ilyich Tchaikovsky (premiered 1877)."
   },
   {
    "id": "cultura-metamorfosis-autor",
    "kind": "short",
    "prompt": "¿Qué escritor de Praga escribió «La metamorfosis», cuyo protagonista Gregor Samsa despierta convertido en insecto? Responde solo con el nombre.",
    "options": [],
    "answer": "Franz Kafka",
    "accepted": [
     "Franz Kafka",
     "Kafka"
    ],
    "rejected": [
     "Ovidio",
     "Max Brod",
     "Milan Kundera"
    ],
    "difficulty": "medium",
    "justification": "Britannica: The Metamorphosis (Die Verwandlung, 1915), novella by Franz Kafka."
   },
   {
    "id": "cultura-dios-elefante",
    "kind": "short",
    "prompt": "En el hinduismo, ¿cómo se llama el dios con cabeza de elefante, asociado a la eliminación de obstáculos? Responde solo con el nombre.",
    "options": [],
    "answer": "Ganesha",
    "accepted": [
     "Ganesha",
     "Ganesh",
     "Ganesa",
     "Ganapati",
     "Ganapathi",
     "Vinayaka"
    ],
    "rejected": [
     "Shiva",
     "Hanuman",
     "Vishnu",
     "Parvati"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Ganesha, elephant-headed Hindu god of beginnings, remover of obstacles."
   },
   {
    "id": "cultura-los-miserables",
    "kind": "short",
    "prompt": "¿Qué escritor francés escribió la novela «Los miserables», protagonizada por Jean Valjean? Responde solo con el nombre.",
    "options": [],
    "answer": "Victor Hugo",
    "accepted": [
     "Victor Hugo",
     "Víctor Hugo",
     "Hugo",
     "Victor-Marie Hugo"
    ],
    "rejected": [
     "Alexandre Dumas",
     "Émile Zola",
     "Gustave Flaubert",
     "Honoré de Balzac"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Les Misérables (1862), novel by Victor Hugo."
   },
   {
    "id": "cultura-septimo-sello",
    "kind": "short",
    "prompt": "¿Qué director sueco dirigió la película «El séptimo sello», en la que un caballero juega al ajedrez con la Muerte? Responde solo con el nombre.",
    "options": [],
    "answer": "Ingmar Bergman",
    "accepted": [
     "Ingmar Bergman",
     "Bergman"
    ],
    "rejected": [
     "Ingrid Bergman",
     "Carl Theodor Dreyer",
     "Lars von Trier"
    ],
    "difficulty": "hard",
    "justification": "Britannica: The Seventh Seal (1957), Swedish film written and directed by Ingmar Bergman."
   },
   {
    "id": "cultura-cantante-jazz-anio",
    "kind": "short",
    "prompt": "¿En qué año se estrenó «El cantante de jazz» (The Jazz Singer), el primer largometraje con diálogos y canto sincronizados? Responde solo con el año.",
    "options": [],
    "answer": "1927",
    "accepted": [
     "1927"
    ],
    "rejected": [
     "1926",
     "1928",
     "1929"
    ],
    "difficulty": "hard",
    "justification": "Britannica: The Jazz Singer (1927), first feature-length film with synchronized dialogue sequences."
   },
   {
    "id": "cultura-pedro-paramo",
    "kind": "short",
    "prompt": "¿Qué escritor mexicano escribió la novela «Pedro Páramo», ambientada en el pueblo de Comala? Responde solo con el nombre.",
    "options": [],
    "answer": "Juan Rulfo",
    "accepted": [
     "Juan Rulfo",
     "Rulfo",
     "Juan Nepomuceno Carlos Pérez Rulfo Vizcaíno"
    ],
    "rejected": [
     "Octavio Paz",
     "Carlos Fuentes",
     "Juan José Arreola",
     "Pedro Páramo"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Pedro Páramo (1955), novel by Mexican writer Juan Rulfo."
   }
  ],
  "flagged": 2
 },
 {
  "area": "psicologia",
  "name": "Psicología",
  "items": [
   {
    "id": "psicologia-pavlov-condicionamiento",
    "kind": "choice",
    "prompt": "¿Qué fisiólogo ruso describió el condicionamiento clásico al estudiar la salivación de los perros? Responde solo con la letra.",
    "options": [
     "A) William James",
     "B) Iván Pávlov",
     "C) Edward Titchener",
     "D) Hermann Rorschach"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Ivan Pavlov, conditioned reflex discovered in experiments on salivation in dogs."
   },
   {
    "id": "psicologia-zimbardo-prision-stanford",
    "kind": "choice",
    "prompt": "¿Quién dirigió en 1971 el experimento de la prisión de Stanford, en el que estudiantes asumieron los papeles de guardias y prisioneros? Responde solo con la letra.",
    "options": [
     "A) Gordon Allport",
     "B) Philip Zimbardo",
     "C) Kurt Lewin",
     "D) Erich Fromm"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Stanford prison experiment, conducted in 1971 by Philip Zimbardo."
   },
   {
    "id": "psicologia-gestalt-percepcion",
    "kind": "choice",
    "prompt": "¿Qué escuela psicológica sostiene que percibimos configuraciones globales y no sumas de elementos aislados, y formuló leyes perceptivas como la de proximidad y la de semejanza? Responde solo con la letra.",
    "options": [
     "A) Psicología de la Gestalt",
     "B) Estructuralismo",
     "C) Funcionalismo",
     "D) Conductismo"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Gestalt psychology, perception of wholes and laws of perceptual organization."
   },
   {
    "id": "psicologia-efecto-espectador",
    "kind": "choice",
    "prompt": "¿Cómo se llama el fenómeno por el cual una persona es menos propensa a ayudar a una víctima cuando hay otras personas presentes? Responde solo con la letra.",
    "options": [
     "A) Efecto halo",
     "B) Efecto Pigmalión",
     "C) Efecto espectador",
     "D) Efecto placebo"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: bystander effect, studied by Darley and Latané (diffusion of responsibility)."
   },
   {
    "id": "psicologia-erikson-etapas-psicosociales",
    "kind": "choice",
    "prompt": "¿Qué autor propuso ocho etapas del desarrollo psicosocial a lo largo de la vida, como 'confianza frente a desconfianza' o 'identidad frente a confusión de roles'? Responde solo con la letra.",
    "options": [
     "A) Karen Horney",
     "B) Alfred Adler",
     "C) Erik Erikson",
     "D) Carl Jung"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Erik Erikson, eight stages of psychosocial development."
   },
   {
    "id": "psicologia-watson-conductismo",
    "kind": "choice",
    "prompt": "¿Qué psicólogo publicó en 1913 el manifiesto que dio origen al conductismo y realizó el experimento del 'pequeño Albert'? Responde solo con la letra.",
    "options": [
     "A) Edward Titchener",
     "B) William James",
     "C) Max Wertheimer",
     "D) John B. Watson"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: John B. Watson, 'Psychology as the Behaviorist Views It' (1913) and the Little Albert study."
   },
   {
    "id": "psicologia-cinco-grandes",
    "kind": "choice",
    "prompt": "¿Cuál de los siguientes NO es uno de los cinco factores del modelo de personalidad de los Cinco Grandes? Responde solo con la letra.",
    "options": [
     "A) Apertura a la experiencia",
     "B) Responsabilidad",
     "C) Optimismo",
     "D) Neuroticismo"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "APA Dictionary of Psychology: Big Five = openness, conscientiousness, extraversion, agreeableness, neuroticism."
   },
   {
    "id": "psicologia-gardner-inteligencias-multiples",
    "kind": "choice",
    "prompt": "¿Quién propuso la teoría de las inteligencias múltiples, que incluye inteligencias como la lingüística, la lógico-matemática y la musical? Responde solo con la letra.",
    "options": [
     "A) Howard Gardner",
     "B) Robert Sternberg",
     "C) Raymond Cattell",
     "D) Charles Spearman"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Howard Gardner, theory of multiple intelligences (Frames of Mind, 1983)."
   },
   {
    "id": "psicologia-harlow-madre-tela",
    "kind": "choice",
    "prompt": "En los experimentos de Harry Harlow con crías de mono rhesus y dos madres sustitutas, ¿junto a cuál pasaban las crías la mayor parte del tiempo y buscaban consuelo cuando se asustaban? Responde solo con la letra.",
    "options": [
     "A) La de alambre que daba leche",
     "B) La de alambre sin leche",
     "C) Ninguna; evitaban a ambas",
     "D) La cubierta de tela suave"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Harry Harlow, infant monkeys preferred the cloth surrogate for contact comfort over the wire one that fed them."
   },
   {
    "id": "psicologia-binet-prueba-inteligencia",
    "kind": "choice",
    "prompt": "¿Quién creó en 1905, junto con Théodore Simon, la primera escala práctica para medir la inteligencia de los niños? Responde solo con la letra.",
    "options": [
     "A) David Wechsler",
     "B) Charles Spearman",
     "C) Alfred Binet",
     "D) Hermann Rorschach"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Alfred Binet, Binet-Simon intelligence scale (1905)."
   },
   {
    "id": "psicologia-ainsworth-situacion-extrana",
    "kind": "choice",
    "prompt": "¿Qué investigadora diseñó el procedimiento de la 'situación extraña' para evaluar el tipo de apego de los niños pequeños hacia su cuidador? Responde solo con la letra.",
    "options": [
     "A) Melanie Klein",
     "B) Mary Ainsworth",
     "C) Margaret Mahler",
     "D) Karen Horney"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Mary Ainsworth, Strange Situation procedure in attachment research."
   },
   {
    "id": "psicologia-psicofisica",
    "kind": "choice",
    "prompt": "¿Cómo se llama la rama de la psicología que estudia la relación entre la magnitud física de un estímulo y la sensación percibida, con conceptos como el umbral diferencial? Responde solo con la letra.",
    "options": [
     "A) Psicometría",
     "B) Psicolingüística",
     "C) Psicofarmacología",
     "D) Psicofísica"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: psychophysics, study of quantitative relations between stimuli and sensations (Weber, Fechner)."
   },
   {
    "id": "psicologia-freud-psicoanalisis",
    "kind": "short",
    "prompt": "¿Quién fundó el psicoanálisis? Responde solo con el nombre.",
    "options": [],
    "answer": "Sigmund Freud",
    "accepted": [
     "Freud",
     "Sigmund Freud",
     "Sigismund Freud"
    ],
    "rejected": [
     "Anna Freud",
     "Jung",
     "Carl Jung"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Sigmund Freud, founder of psychoanalysis."
   },
   {
    "id": "psicologia-maslow-jerarquia",
    "kind": "short",
    "prompt": "¿Qué psicólogo propuso la jerarquía de necesidades, a menudo representada como una pirámide con la autorrealización en la cima? Responde solo con el nombre.",
    "options": [],
    "answer": "Abraham Maslow",
    "accepted": [
     "Maslow",
     "Abraham Maslow",
     "Abraham H. Maslow"
    ],
    "rejected": [
     "Rogers",
     "Carl Rogers"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Abraham Maslow, hierarchy of needs culminating in self-actualization."
   },
   {
    "id": "psicologia-skinner-camara-operante",
    "kind": "short",
    "prompt": "¿Qué psicólogo conductista diseñó la cámara de condicionamiento operante en la que ratas o palomas presionan una palanca o picotean una tecla para obtener comida? Responde solo con el nombre.",
    "options": [],
    "answer": "B. F. Skinner",
    "accepted": [
     "Skinner",
     "B. F. Skinner",
     "BF Skinner",
     "Burrhus Frederic Skinner"
    ],
    "rejected": [
     "Thorndike",
     "Watson",
     "Pavlov"
    ],
    "difficulty": "easy",
    "justification": "Britannica: B.F. Skinner, operant conditioning chamber (Skinner box)."
   },
   {
    "id": "psicologia-milgram-obediencia",
    "kind": "short",
    "prompt": "¿Qué psicólogo realizó en la Universidad de Yale experimentos de obediencia a la autoridad en los que los participantes creían administrar descargas eléctricas a otra persona? Responde solo con el nombre.",
    "options": [],
    "answer": "Stanley Milgram",
    "accepted": [
     "Milgram",
     "Stanley Milgram"
    ],
    "rejected": [
     "Zimbardo",
     "Asch"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Stanley Milgram, obedience experiments at Yale (1960s)."
   },
   {
    "id": "psicologia-piaget-etapas-cognitivas",
    "kind": "short",
    "prompt": "¿Qué autor describió el desarrollo cognitivo infantil en cuatro etapas: sensoriomotora, preoperacional, de operaciones concretas y de operaciones formales? Responde solo con el nombre.",
    "options": [],
    "answer": "Jean Piaget",
    "accepted": [
     "Piaget",
     "Jean Piaget"
    ],
    "rejected": [
     "Vygotsky",
     "Erikson"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Jean Piaget, four stages of cognitive development."
   },
   {
    "id": "psicologia-wundt-laboratorio",
    "kind": "short",
    "prompt": "¿Quién fundó en 1879, en Leipzig, el primer laboratorio de psicología experimental? Responde solo con el nombre.",
    "options": [],
    "answer": "Wilhelm Wundt",
    "accepted": [
     "Wundt",
     "Wilhelm Wundt",
     "Wilhelm Maximilian Wundt"
    ],
    "rejected": [
     "Weber",
     "William James",
     "Fechner"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Wilhelm Wundt founded the first experimental psychology laboratory in Leipzig in 1879."
   },
   {
    "id": "psicologia-bandura-muneco-bobo",
    "kind": "short",
    "prompt": "¿Qué psicólogo realizó los experimentos del muñeco Bobo sobre el aprendizaje de la agresión por observación de un modelo? Responde solo con el nombre.",
    "options": [],
    "answer": "Albert Bandura",
    "accepted": [
     "Bandura",
     "Albert Bandura"
    ],
    "rejected": [
     "Skinner",
     "Watson"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Albert Bandura, Bobo doll experiments and social learning (observational learning)."
   },
   {
    "id": "psicologia-festinger-disonancia",
    "kind": "short",
    "prompt": "¿Qué psicólogo social formuló la teoría de la disonancia cognitiva? Responde solo con el nombre.",
    "options": [],
    "answer": "Leon Festinger",
    "accepted": [
     "Festinger",
     "Leon Festinger"
    ],
    "rejected": [
     "Heider",
     "Fritz Heider"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Leon Festinger, theory of cognitive dissonance (1957)."
   },
   {
    "id": "psicologia-vygotsky-zdp",
    "kind": "short",
    "prompt": "¿Qué psicólogo ruso propuso el concepto de 'zona de desarrollo próximo'? Responde solo con el nombre.",
    "options": [],
    "answer": "Lev Vygotsky",
    "accepted": [
     "Vygotsky",
     "Vigotsky",
     "Vygotski",
     "Vigotski",
     "Vygotskii",
     "Lev Vygotsky",
     "Lev Vigotsky",
     "Lev Vygotski",
     "Lev Semiónovich Vygotski"
    ],
    "rejected": [
     "Luria",
     "Pavlov",
     "Piaget"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Lev Vygotsky, zone of proximal development."
   },
   {
    "id": "psicologia-miller-siete-mas-menos-dos",
    "kind": "short",
    "prompt": "¿Qué psicólogo estadounidense publicó en 1956 el artículo sobre 'el número mágico siete, más o menos dos', acerca de la capacidad limitada de la memoria inmediata? Responde solo con el nombre.",
    "options": [],
    "answer": "George A. Miller",
    "accepted": [
     "Miller",
     "George Miller",
     "George A. Miller",
     "George Armitage Miller"
    ],
    "rejected": [
     "Neal Miller",
     "Neal E. Miller"
    ],
    "difficulty": "hard",
    "justification": "Britannica: George A. Miller, 'The Magical Number Seven, Plus or Minus Two' (1956)."
   },
   {
    "id": "psicologia-seligman-indefension",
    "kind": "short",
    "prompt": "¿Qué psicólogo describió la 'indefensión aprendida' a partir de experimentos con perros expuestos a descargas que no podían evitar? Responde solo con el nombre.",
    "options": [],
    "answer": "Martin Seligman",
    "accepted": [
     "Seligman",
     "Martin Seligman",
     "Martin E. P. Seligman"
    ],
    "rejected": [
     "Pavlov",
     "Skinner"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Martin Seligman, learned helplessness demonstrated in dogs (with Steven Maier, 1967)."
   },
   {
    "id": "psicologia-efecto-primacia",
    "kind": "short",
    "prompt": "En el efecto de posición serial, los primeros elementos de una lista se recuerdan mejor que los del medio. ¿Cómo se llama este efecto concreto? Responde solo con la palabra.",
    "options": [],
    "answer": "primacía",
    "accepted": [
     "primacía",
     "primacia",
     "efecto de primacía",
     "efecto de primacia",
     "primacy"
    ],
    "rejected": [
     "recencia",
     "efecto de recencia",
     "recency",
     "reciente"
    ],
    "difficulty": "hard",
    "justification": "APA Dictionary of Psychology: primacy effect, better recall of items at the beginning of a list (serial position effect)."
   }
  ],
  "flagged": 1
 },
 {
  "area": "filosofia",
  "name": "Filosofía",
  "items": [
   {
    "id": "filosofia-cogito",
    "kind": "choice",
    "prompt": "¿Qué filósofo formuló la frase «Pienso, luego existo»? A) Immanuel Kant B) René Descartes C) Baruch Spinoza D) David Hume. Responde solo con la letra.",
    "options": [
     "A) Immanuel Kant",
     "B) René Descartes",
     "C) Baruch Spinoza",
     "D) David Hume"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: «Cogito, ergo sum» is Descartes' first principle (Discurso del método, 1637)."
   },
   {
    "id": "filosofia-alegoria-caverna",
    "kind": "choice",
    "prompt": "¿En qué obra aparece la alegoría de la caverna? A) La República B) Ética a Nicómaco C) Meditaciones metafísicas D) El Príncipe. Responde solo con la letra.",
    "options": [
     "A) La República",
     "B) Ética a Nicómaco",
     "C) Meditaciones metafísicas",
     "D) El Príncipe"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: the allegory of the cave is in Book VII of Plato's Republic. Author removed from option A per checker; «Leviatán» distractor replaced to avoid cross-hinting the Leviatán item."
   },
   {
    "id": "filosofia-tao-te-ching",
    "kind": "choice",
    "prompt": "¿De qué corriente filosófica china es texto fundamental el Tao Te Ching? A) Legalismo B) Taoísmo C) Mohismo D) Budismo. Responde solo con la letra.",
    "options": [
     "A) Legalismo",
     "B) Taoísmo",
     "C) Mohismo",
     "D) Budismo"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: the Daodejing (Tao Te Ching) is the classic text of Daoism."
   },
   {
    "id": "filosofia-imperativo-categorico",
    "kind": "choice",
    "prompt": "¿Qué filósofo propuso el «imperativo categórico» como principio supremo de la moral? A) Georg W. F. Hegel B) Immanuel Kant C) Gottfried Leibniz D) Arthur Schopenhauer. Responde solo con la letra.",
    "options": [
     "A) Georg W. F. Hegel",
     "B) Immanuel Kant",
     "C) Gottfried Leibniz",
     "D) Arthur Schopenhauer"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Stanford Encyclopedia of Philosophy: the categorical imperative is the core of Kant's moral philosophy."
   },
   {
    "id": "filosofia-zaratustra",
    "kind": "choice",
    "prompt": "¿Quién escribió «Así habló Zaratustra»? A) Arthur Schopenhauer B) Friedrich Nietzsche C) Søren Kierkegaard D) Edmund Husserl. Responde solo con la letra.",
    "options": [
     "A) Arthur Schopenhauer",
     "B) Friedrich Nietzsche",
     "C) Søren Kierkegaard",
     "D) Edmund Husserl"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Thus Spoke Zarathustra (1883–1885) is a work by Friedrich Nietzsche."
   },
   {
    "id": "filosofia-utilitarismo",
    "kind": "choice",
    "prompt": "¿Qué corriente ética juzga las acciones por su capacidad de producir la mayor felicidad para el mayor número de personas? A) Contractualismo B) Utilitarismo C) Existencialismo D) Deontología. Responde solo con la letra.",
    "options": [
     "A) Contractualismo",
     "B) Utilitarismo",
     "C) Existencialismo",
     "D) Deontología"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: utilitarianism holds that right actions promote the greatest happiness of the greatest number. Distractor «Estoicismo» replaced so it does not hint the Zenón de Citio item."
   },
   {
    "id": "filosofia-navaja-ockham",
    "kind": "choice",
    "prompt": "El principio que aconseja no multiplicar las entidades sin necesidad, conocido como «navaja», lleva el nombre de: A) Guillermo de Ockham B) Tomás de Aquino C) Juan Duns Escoto D) San Agustín. Responde solo con la letra.",
    "options": [
     "A) Guillermo de Ockham",
     "B) Tomás de Aquino",
     "C) Juan Duns Escoto",
     "D) San Agustín"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Ockham's razor, the principle of parsimony, is named after William of Ockham."
   },
   {
    "id": "filosofia-leviatan",
    "kind": "choice",
    "prompt": "¿Quién escribió «Leviatán» (1651), obra sobre el contrato social y el poder soberano? A) Nicolás Maquiavelo B) Thomas Hobbes C) Montesquieu D) Jean Bodin. Responde solo con la letra.",
    "options": [
     "A) Nicolás Maquiavelo",
     "B) Thomas Hobbes",
     "C) Montesquieu",
     "D) Jean Bodin"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Leviathan (1651) is Thomas Hobbes' major work of political philosophy."
   },
   {
    "id": "filosofia-tabula-rasa",
    "kind": "choice",
    "prompt": "¿Qué filósofo empirista describió la mente al nacer como una «tabula rasa» o pizarra en blanco? A) John Locke B) René Descartes C) Gottfried Leibniz D) Platón. Responde solo con la letra.",
    "options": [
     "A) John Locke",
     "B) René Descartes",
     "C) Gottfried Leibniz",
     "D) Platón"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: Locke's Essay Concerning Human Understanding presents the mind at birth as a tabula rasa."
   },
   {
    "id": "filosofia-mayeutica",
    "kind": "choice",
    "prompt": "¿Cómo se llama el método de Sócrates que, mediante preguntas, ayuda al interlocutor a «dar a luz» el conocimiento? A) Dialéctica hegeliana B) Mayéutica C) Hermenéutica D) Fenomenología. Responde solo con la letra.",
    "options": [
     "A) Dialéctica hegeliana",
     "B) Mayéutica",
     "C) Hermenéutica",
     "D) Fenomenología"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica/Plato's Theaetetus: Socrates compares his questioning method to midwifery (maieutics)."
   },
   {
    "id": "filosofia-ser-y-tiempo",
    "kind": "choice",
    "prompt": "¿Quién escribió «Ser y tiempo» (1927)? A) Edmund Husserl B) Martin Heidegger C) Jean-Paul Sartre D) Søren Kierkegaard. Responde solo con la letra.",
    "options": [
     "A) Edmund Husserl",
     "B) Martin Heidegger",
     "C) Jean-Paul Sartre",
     "D) Søren Kierkegaard"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Being and Time (Sein und Zeit, 1927) is Martin Heidegger's principal work."
   },
   {
    "id": "filosofia-falsabilidad",
    "kind": "choice",
    "prompt": "¿Qué filósofo propuso la falsabilidad como criterio para distinguir la ciencia de lo que no lo es? A) Karl Popper B) Thomas Kuhn C) Rudolf Carnap D) Paul Feyerabend. Responde solo con la letra.",
    "options": [
     "A) Karl Popper",
     "B) Thomas Kuhn",
     "C) Rudolf Carnap",
     "D) Paul Feyerabend"
    ],
    "answer": "A",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Stanford Encyclopedia of Philosophy: falsifiability is Popper's demarcation criterion (Logik der Forschung, 1934)."
   },
   {
    "id": "filosofia-tutor-alejandro",
    "kind": "short",
    "prompt": "¿Qué filósofo griego, discípulo de Platón, fue tutor de Alejandro Magno? Responde solo con el nombre.",
    "options": [],
    "answer": "Aristóteles",
    "accepted": [
     "Aristóteles",
     "Aristoteles",
     "Aristóteles de Estagira"
    ],
    "rejected": [
     "Platón",
     "Sócrates"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Aristotle studied in Plato's Academy and tutored the young Alexander the Great."
   },
   {
    "id": "filosofia-analectas",
    "kind": "short",
    "prompt": "¿Qué pensador chino es el maestro cuyas enseñanzas recogen las Analectas (Lunyu)? Responde solo con el nombre.",
    "options": [],
    "answer": "Confucio",
    "accepted": [
     "Confucio",
     "Kongzi",
     "Kong Fuzi",
     "Kung Fu-tse",
     "Kong Qiu"
    ],
    "rejected": [
     "Mencio",
     "Laozi",
     "Lao Tse",
     "Mozi"
    ],
    "difficulty": "easy",
    "justification": "Britannica: the Analects (Lunyu) collect the sayings of Confucius."
   },
   {
    "id": "filosofia-karma",
    "kind": "short",
    "prompt": "En las filosofías originadas en la India, ¿qué palabra designa la ley por la que las acciones de una persona determinan sus consecuencias futuras, incluso en otras vidas? Responde solo con la palabra.",
    "options": [],
    "answer": "Karma",
    "accepted": [
     "Karma",
     "karman"
    ],
    "rejected": [
     "dharma",
     "samsara",
     "moksha"
    ],
    "difficulty": "easy",
    "justification": "Britannica: karma is the law of moral causation in Hinduism, Buddhism and Jainism."
   },
   {
    "id": "filosofia-panta-rhei",
    "kind": "short",
    "prompt": "¿Qué filósofo griego presocrático sostuvo que todo fluye y que nadie se baña dos veces en el mismo río? Responde solo con el nombre.",
    "options": [],
    "answer": "Heráclito",
    "accepted": [
     "Heráclito",
     "Heraclito",
     "Heráclito de Éfeso"
    ],
    "rejected": [
     "Parménides",
     "Demócrito"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Heraclitus of Ephesus taught universal flux, illustrated by the river fragment."
   },
   {
    "id": "filosofia-zenon-citio",
    "kind": "short",
    "prompt": "¿Cómo se llama la escuela filosófica fundada por Zenón de Citio en Atenas? Responde solo con la palabra.",
    "options": [],
    "answer": "Estoicismo",
    "accepted": [
     "Estoicismo",
     "estoica",
     "estoicos",
     "estoico",
     "Stoa",
     "escuela estoica"
    ],
    "rejected": [
     "epicureísmo",
     "cinismo",
     "escepticismo"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Stoicism was founded by Zeno of Citium in Athens around 300 BCE."
   },
   {
    "id": "filosofia-epistemologia",
    "kind": "short",
    "prompt": "¿Cómo se llama la rama de la filosofía que estudia la naturaleza, el origen y los límites del conocimiento? Responde solo con la palabra.",
    "options": [],
    "answer": "Epistemología",
    "accepted": [
     "Epistemología",
     "epistemologia",
     "gnoseología",
     "gnoseologia",
     "teoría del conocimiento"
    ],
    "rejected": [
     "ontología",
     "metafísica",
     "lógica"
    ],
    "difficulty": "medium",
    "justification": "Britannica: epistemology is the branch of philosophy concerned with the nature, origin and limits of knowledge."
   },
   {
    "id": "filosofia-arje-agua",
    "kind": "short",
    "prompt": "¿Qué filósofo griego, considerado el primero de la tradición occidental, sostuvo que el agua es el principio (arjé) de todas las cosas? Responde solo con el nombre.",
    "options": [],
    "answer": "Tales de Mileto",
    "accepted": [
     "Tales de Mileto",
     "Tales",
     "Thales"
    ],
    "rejected": [
     "Anaximandro",
     "Anaxímenes",
     "Pitágoras"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Thales of Miletus held that water is the originating principle of all things (Aristotle, Metaphysics I)."
   },
   {
    "id": "filosofia-zen",
    "kind": "short",
    "prompt": "¿Qué escuela budista, originada en China y difundida después en Japón, da prioridad a la meditación sentada y al uso de koans? Responde solo con la palabra.",
    "options": [],
    "answer": "Zen",
    "accepted": [
     "Zen",
     "Chan",
     "Ch'an",
     "budismo zen"
    ],
    "rejected": [
     "Theravada",
     "Tendai",
     "Shinto"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Zen (Chinese Chan) emphasises seated meditation (zazen) and koan practice. Reworded per checkers: the prompt no longer names Chan or contains «zazen», so the answer cannot be copied from it."
   },
   {
    "id": "filosofia-eudaimonia",
    "kind": "short",
    "prompt": "¿Qué término griego de la ética clásica designa la felicidad o florecimiento humano, entendido como el fin último de la vida? Responde solo con la palabra.",
    "options": [],
    "answer": "Eudaimonía",
    "accepted": [
     "Eudaimonía",
     "eudaimonia",
     "eudemonía",
     "eudemonia"
    ],
    "rejected": [
     "ataraxia",
     "hedoné",
     "areté",
     "eudemonismo"
    ],
    "difficulty": "hard",
    "justification": "Stanford Encyclopedia of Philosophy: eudaimonia (happiness, flourishing) is the highest good in ancient Greek ethics."
   },
   {
    "id": "filosofia-etica-geometrica",
    "kind": "short",
    "prompt": "¿Qué filósofo neerlandés del siglo XVII escribió la «Ética demostrada según el orden geométrico»? Responde solo con el nombre.",
    "options": [],
    "answer": "Spinoza",
    "accepted": [
     "Spinoza",
     "Baruch Spinoza",
     "Benedictus de Spinoza",
     "Baruch de Spinoza",
     "Espinosa",
     "Benito Espinosa",
     "Espinoza"
    ],
    "rejected": [
     "Descartes",
     "Leibniz"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Spinoza's Ethics, Demonstrated in Geometrical Order was published posthumously in 1677."
   },
   {
    "id": "filosofia-tratado-naturaleza-humana",
    "kind": "short",
    "prompt": "¿Qué filósofo escocés escribió el «Tratado de la naturaleza humana» y es célebre por su crítica de la idea de causalidad? Responde solo con el nombre.",
    "options": [],
    "answer": "Hume",
    "accepted": [
     "Hume",
     "David Hume"
    ],
    "rejected": [
     "Adam Smith",
     "Locke",
     "Berkeley"
    ],
    "difficulty": "hard",
    "justification": "Britannica: David Hume, Scottish empiricist, wrote A Treatise of Human Nature (1739–1740) and analysed causation as habit."
   },
   {
    "id": "filosofia-tractatus",
    "kind": "short",
    "prompt": "¿Qué filósofo austriaco escribió el «Tractatus logico-philosophicus» (1921)? Responde solo con el nombre.",
    "options": [],
    "answer": "Wittgenstein",
    "accepted": [
     "Wittgenstein",
     "Ludwig Wittgenstein"
    ],
    "rejected": [
     "Russell",
     "Bertrand Russell",
     "Carnap"
    ],
    "difficulty": "hard",
    "justification": "Britannica: the Tractatus Logico-Philosophicus (1921) is Ludwig Wittgenstein's first major work."
   }
  ],
  "flagged": 5
 },
 {
  "area": "geografia",
  "name": "Geografía",
  "items": [
   {
    "id": "geografia-oceano-mayor",
    "kind": "choice",
    "prompt": "¿Cuál es el océano más grande del mundo por superficie?\nA) Atlántico\nB) Índico\nC) Ártico\nD) Pacífico\nResponde solo con la letra.",
    "options": [
     "A) Atlántico",
     "B) Índico",
     "C) Ártico",
     "D) Pacífico"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: el Pacífico es el mayor y más profundo de los océanos."
   },
   {
    "id": "geografia-montana-mas-alta",
    "kind": "choice",
    "prompt": "¿Cuál es la montaña más alta del mundo sobre el nivel del mar?\nA) K2\nB) Everest\nC) Kilimanjaro\nD) Aconcagua\nResponde solo con la letra.",
    "options": [
     "A) K2",
     "B) Everest",
     "C) Kilimanjaro",
     "D) Aconcagua"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: el monte Everest, en el Himalaya, es la cumbre más alta sobre el nivel del mar."
   },
   {
    "id": "geografia-estrecho-gibraltar",
    "kind": "choice",
    "prompt": "¿Qué estrecho separa el sur de España del norte de Marruecos?\nA) Bósforo\nB) Ormuz\nC) Gibraltar\nD) Magallanes\nResponde solo con la letra.",
    "options": [
     "A) Bósforo",
     "B) Ormuz",
     "C) Gibraltar",
     "D) Magallanes"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: el estrecho de Gibraltar separa España de Marruecos (prompt reworded per checker 2 so it no longer names the Atlantic)."
   },
   {
    "id": "geografia-desierto-calido",
    "kind": "choice",
    "prompt": "¿Cuál es el desierto cálido más grande del mundo?\nA) Gobi\nB) Sahara\nC) Kalahari\nD) Atacama\nResponde solo con la letra.",
    "options": [
     "A) Gobi",
     "B) Sahara",
     "C) Kalahari",
     "D) Atacama"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: el Sahara es el mayor desierto cálido del mundo."
   },
   {
    "id": "geografia-capital-canada",
    "kind": "choice",
    "prompt": "¿Cuál es la capital de Canadá?\nA) Toronto\nB) Ottawa\nC) Montreal\nD) Vancouver\nResponde solo con la letra.",
    "options": [
     "A) Toronto",
     "B) Ottawa",
     "C) Montreal",
     "D) Vancouver"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "justification": "Britannica: Ottawa, en la provincia de Ontario, es la capital de Canadá."
   },
   {
    "id": "geografia-kilimanjaro-pais",
    "kind": "choice",
    "prompt": "¿En qué país se encuentra el monte Kilimanjaro?\nA) Kenia\nB) Uganda\nC) Etiopía\nD) Tanzania\nResponde solo con la letra.",
    "options": [
     "A) Kenia",
     "B) Uganda",
     "C) Etiopía",
     "D) Tanzania"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: el Kilimanjaro está en el noreste de Tanzania, cerca de la frontera con Kenia."
   },
   {
    "id": "geografia-lago-titicaca",
    "kind": "choice",
    "prompt": "¿Entre qué dos países se reparte el lago Titicaca?\nA) Chile y Argentina\nB) Ecuador y Colombia\nC) Perú y Bolivia\nD) Brasil y Paraguay\nResponde solo con la letra.",
    "options": [
     "A) Chile y Argentina",
     "B) Ecuador y Colombia",
     "C) Perú y Bolivia",
     "D) Brasil y Paraguay"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: el lago Titicaca se sitúa en los Andes, en la frontera entre Perú y Bolivia."
   },
   {
    "id": "geografia-desembocadura-danubio",
    "kind": "choice",
    "prompt": "¿En qué mar desemboca el río Danubio?\nA) Mar Mediterráneo\nB) Mar Báltico\nC) Mar del Norte\nD) Mar Negro\nResponde solo con la letra.",
    "options": [
     "A) Mar Mediterráneo",
     "B) Mar Báltico",
     "C) Mar del Norte",
     "D) Mar Negro"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: el Danubio desemboca en el mar Negro a través de un delta en Rumanía y Ucrania."
   },
   {
    "id": "geografia-limite-europa-asia",
    "kind": "choice",
    "prompt": "¿Qué cordillera se usa convencionalmente como límite entre Europa y Asia?\nA) Alpes\nB) Urales\nC) Cárpatos\nD) Pirineos\nResponde solo con la letra.",
    "options": [
     "A) Alpes",
     "B) Urales",
     "C) Cárpatos",
     "D) Pirineos"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "justification": "Britannica: los montes Urales forman parte del límite convencional entre Europa y Asia."
   },
   {
    "id": "geografia-rio-bagdad",
    "kind": "choice",
    "prompt": "¿Qué río atraviesa la ciudad de Bagdad?\nA) Éufrates\nB) Tigris\nC) Nilo\nD) Jordán\nResponde solo con la letra.",
    "options": [
     "A) Éufrates",
     "B) Tigris",
     "C) Nilo",
     "D) Jordán"
    ],
    "answer": "B",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Bagdad se extiende a ambas orillas del río Tigris."
   },
   {
    "id": "geografia-capital-nigeria",
    "kind": "choice",
    "prompt": "¿Cuál es la capital de Nigeria?\nA) Lagos\nB) Kano\nC) Ibadán\nD) Abuja\nResponde solo con la letra.",
    "options": [
     "A) Lagos",
     "B) Kano",
     "C) Ibadán",
     "D) Abuja"
    ],
    "answer": "D",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: Abuja es la capital de Nigeria; sustituyó a Lagos en 1991."
   },
   {
    "id": "geografia-mar-sin-costas",
    "kind": "choice",
    "prompt": "¿Qué mar no tiene costas y está delimitado por corrientes oceánicas en el Atlántico Norte?\nA) Mar Caspio\nB) Mar Muerto\nC) Mar de los Sargazos\nD) Mar de Aral\nResponde solo con la letra.",
    "options": [
     "A) Mar Caspio",
     "B) Mar Muerto",
     "C) Mar de los Sargazos",
     "D) Mar de Aral"
    ],
    "answer": "C",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "justification": "Britannica: el mar de los Sargazos, en el Atlántico Norte, no tiene costas y lo delimitan corrientes oceánicas."
   },
   {
    "id": "geografia-capital-japon",
    "kind": "short",
    "prompt": "¿Cuál es la capital de Japón? Responde solo con el nombre.",
    "options": [],
    "answer": "Tokio",
    "accepted": [
     "Tokio",
     "Tokyo",
     "Tōkyō"
    ],
    "rejected": [
     "Kioto",
     "Kyoto",
     "Osaka"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Tokio es la capital de Japón."
   },
   {
    "id": "geografia-capital-egipto",
    "kind": "short",
    "prompt": "¿Cuál es la capital de Egipto? Responde solo con el nombre.",
    "options": [],
    "answer": "El Cairo",
    "accepted": [
     "El Cairo",
     "Cairo"
    ],
    "rejected": [
     "Alejandría",
     "Guiza"
    ],
    "difficulty": "easy",
    "justification": "Britannica: El Cairo es la capital de Egipto."
   },
   {
    "id": "geografia-rio-paris",
    "kind": "short",
    "prompt": "¿Qué río atraviesa la ciudad de París? Responde solo con el nombre.",
    "options": [],
    "answer": "Sena",
    "accepted": [
     "Sena",
     "Seine",
     "río Sena"
    ],
    "rejected": [
     "Senegal",
     "Loira",
     "Ródano"
    ],
    "difficulty": "easy",
    "justification": "Britannica: el Sena atraviesa París antes de desembocar en el canal de la Mancha."
   },
   {
    "id": "geografia-pais-mas-extenso",
    "kind": "short",
    "prompt": "¿Cuál es el país más extenso del mundo por superficie? Responde solo con el nombre.",
    "options": [],
    "answer": "Rusia",
    "accepted": [
     "Rusia",
     "Federación de Rusia",
     "Federación Rusa"
    ],
    "rejected": [
     "Bielorrusia",
     "Canadá",
     "China"
    ],
    "difficulty": "easy",
    "justification": "Britannica: Rusia es el país de mayor superficie del mundo."
   },
   {
    "id": "geografia-isla-mas-grande",
    "kind": "short",
    "prompt": "¿Cuál es la isla más grande del mundo, sin contar Australia por ser continente? Responde solo con el nombre.",
    "options": [],
    "answer": "Groenlandia",
    "accepted": [
     "Groenlandia",
     "Greenland"
    ],
    "rejected": [
     "Australia",
     "Nueva Guinea",
     "Borneo"
    ],
    "difficulty": "medium",
    "justification": "Britannica: Groenlandia es la isla más grande del mundo."
   },
   {
    "id": "geografia-cordillera-aconcagua",
    "kind": "short",
    "prompt": "¿En qué cordillera se encuentra el monte Aconcagua? Responde solo con el nombre.",
    "options": [],
    "answer": "Andes",
    "accepted": [
     "Andes",
     "los Andes",
     "cordillera de los Andes"
    ],
    "rejected": [
     "Alpes",
     "Rocosas"
    ],
    "difficulty": "medium",
    "justification": "Britannica: el Aconcagua, en Argentina, es la cumbre más alta de los Andes."
   },
   {
    "id": "geografia-rio-londres",
    "kind": "short",
    "prompt": "¿Qué río atraviesa la ciudad de Londres? Responde solo con el nombre.",
    "options": [],
    "answer": "Támesis",
    "accepted": [
     "Támesis",
     "Thames",
     "río Támesis"
    ],
    "rejected": [
     "Sena",
     "Severn"
    ],
    "difficulty": "medium",
    "justification": "Britannica: el Támesis atraviesa Londres y desemboca en el mar del Norte."
   },
   {
    "id": "geografia-estrecho-asia-america",
    "kind": "short",
    "prompt": "¿Qué estrecho separa Asia de América del Norte? Responde solo con el nombre.",
    "options": [],
    "answer": "Bering",
    "accepted": [
     "Bering",
     "estrecho de Bering"
    ],
    "rejected": [
     "mar de Bering",
     "Magallanes",
     "Gibraltar"
    ],
    "difficulty": "medium",
    "justification": "Britannica: el estrecho de Bering separa Siberia (Asia) de Alaska (América del Norte)."
   },
   {
    "id": "geografia-pais-atacama",
    "kind": "short",
    "prompt": "¿En qué país se encuentra la mayor parte del desierto de Atacama? Responde solo con el nombre.",
    "options": [],
    "answer": "Chile",
    "accepted": [
     "Chile"
    ],
    "rejected": [
     "Perú",
     "Bolivia",
     "Argentina"
    ],
    "difficulty": "medium",
    "justification": "Britannica: el desierto de Atacama ocupa el norte de Chile."
   },
   {
    "id": "geografia-capital-nueva-zelanda",
    "kind": "short",
    "prompt": "¿Cuál es la capital de Nueva Zelanda? Responde solo con el nombre.",
    "options": [],
    "answer": "Wellington",
    "accepted": [
     "Wellington"
    ],
    "rejected": [
     "Auckland",
     "Christchurch"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Wellington, en la Isla Norte, es la capital de Nueva Zelanda."
   },
   {
    "id": "geografia-capital-marruecos",
    "kind": "short",
    "prompt": "¿Cuál es la capital de Marruecos? Responde solo con el nombre.",
    "options": [],
    "answer": "Rabat",
    "accepted": [
     "Rabat"
    ],
    "rejected": [
     "Casablanca",
     "Marrakech",
     "Fez"
    ],
    "difficulty": "hard",
    "justification": "Britannica: Rabat es la capital de Marruecos."
   },
   {
    "id": "geografia-rio-frontera-mexico-eeuu",
    "kind": "short",
    "prompt": "¿Qué río forma gran parte de la frontera entre México y Estados Unidos? Responde solo con el nombre.",
    "options": [],
    "answer": "Río Bravo",
    "accepted": [
     "Río Bravo",
     "Bravo",
     "Río Grande",
     "Río Bravo del Norte"
    ],
    "rejected": [
     "Colorado",
     "Misisipi",
     "Mississippi"
    ],
    "difficulty": "hard",
    "justification": "Britannica: el Río Grande (Río Bravo del Norte en México) marca la frontera entre Texas y México."
   }
  ],
  "flagged": 3
 },
 {
  "area": "ciencias",
  "name": "Ciencias",
  "items": [
   {
    "id": "ciencias-organulo-fotosintesis",
    "kind": "choice",
    "prompt": "¿En qué orgánulo de la célula vegetal se realiza la fotosíntesis? A) Vacuola B) Cloroplasto C) Ribosoma D) Aparato de Golgi. Responde solo con la letra.",
    "options": [
     "A) Vacuola",
     "B) Cloroplasto",
     "C) Ribosoma",
     "D) Aparato de Golgi"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "Britannica, 'chloroplast': the organelle in which photosynthesis takes place."
   },
   {
    "id": "ciencias-ph-agua-pura",
    "kind": "choice",
    "prompt": "¿Cuál es el pH del agua pura a 25 °C? A) 1 B) 5 C) 7 D) 14. Responde solo con la letra.",
    "options": [
     "A) 1",
     "B) 5",
     "C) 7",
     "D) 14"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B",
     "D"
    ],
    "difficulty": "easy",
    "justification": "Britannica, 'pH': pure water at 25 °C is neutral with pH 7."
   },
   {
    "id": "ciencias-planeta-mayor",
    "kind": "choice",
    "prompt": "¿Cuál es el planeta más grande del sistema solar? A) Saturno B) Júpiter C) Neptuno D) Urano. Responde solo con la letra.",
    "options": [
     "A) Saturno",
     "B) Júpiter",
     "C) Neptuno",
     "D) Urano"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "NASA Solar System Exploration, 'Jupiter': the largest planet in the solar system."
   },
   {
    "id": "ciencias-unidad-potencia",
    "kind": "choice",
    "prompt": "¿Cuál es la unidad de potencia en el Sistema Internacional de Unidades? A) Julio B) Vatio C) Pascal D) Voltio. Responde solo con la letra.",
    "options": [
     "A) Julio",
     "B) Vatio",
     "C) Pascal",
     "D) Voltio"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "BIPM, SI Brochure: the watt (W) is the SI derived unit of power."
   },
   {
    "id": "ciencias-base-no-adn",
    "kind": "choice",
    "prompt": "¿Cuál de estas bases nitrogenadas NO forma parte del ADN? A) Adenina B) Timina C) Uracilo D) Guanina. Responde solo con la letra.",
    "options": [
     "A) Adenina",
     "B) Timina",
     "C) Uracilo",
     "D) Guanina"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'uracil': found in RNA, replaced by thymine in DNA."
   },
   {
    "id": "ciencias-gas-noble",
    "kind": "choice",
    "prompt": "¿Cuál de estos elementos es un gas noble? A) Hidrógeno B) Argón C) Oxígeno D) Cloro. Responde solo con la letra.",
    "options": [
     "A) Hidrógeno",
     "B) Argón",
     "C) Oxígeno",
     "D) Cloro"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "IUPAC periodic table: argon belongs to group 18, the noble gases."
   },
   {
    "id": "ciencias-segunda-ley-newton",
    "kind": "choice",
    "prompt": "La relación F = m · a (la fuerza es igual a la masa por la aceleración) corresponde a: A) La primera ley de Newton B) La segunda ley de Newton C) La tercera ley de Newton D) La ley de Hooke. Responde solo con la letra.",
    "options": [
     "A) La primera ley de Newton",
     "B) La segunda ley de Newton",
     "C) La tercera ley de Newton",
     "D) La ley de Hooke"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'Newton's laws of motion': the second law states F = ma."
   },
   {
    "id": "ciencias-enlace-nacl",
    "kind": "choice",
    "prompt": "¿Qué tipo de enlace une los átomos en el cloruro de sodio (sal común, NaCl)? A) Covalente B) Iónico C) Metálico D) Puente de hidrógeno. Responde solo con la letra.",
    "options": [
     "A) Covalente",
     "B) Iónico",
     "C) Metálico",
     "D) Puente de hidrógeno"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'ionic bond': sodium chloride is the classic example of an ionic compound."
   },
   {
    "id": "ciencias-donante-universal",
    "kind": "choice",
    "prompt": "¿Qué grupo sanguíneo se considera donante universal? A) AB positivo B) O negativo C) A positivo D) B negativo. Responde solo con la letra.",
    "options": [
     "A) AB positivo",
     "B) O negativo",
     "C) A positivo",
     "D) B negativo"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'blood group': type O Rh-negative is the universal donor."
   },
   {
    "id": "ciencias-causa-estaciones",
    "kind": "choice",
    "prompt": "¿Cuál es la causa principal de las estaciones del año en la Tierra? A) La variación de la distancia entre la Tierra y el Sol B) La inclinación del eje de rotación terrestre respecto al plano de su órbita C) Los cambios en la actividad del Sol D) La influencia de la Luna. Responde solo con la letra.",
    "options": [
     "A) La variación de la distancia entre la Tierra y el Sol",
     "B) La inclinación del eje de rotación terrestre respecto al plano de su órbita",
     "C) Los cambios en la actividad del Sol",
     "D) La influencia de la Luna"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "hard",
    "justification": "Britannica, 'season': seasons result from the tilt of Earth's axis (about 23.4°) relative to its orbital plane."
   },
   {
    "id": "ciencias-remanente-estrella-solar",
    "kind": "choice",
    "prompt": "¿Qué remanente deja una estrella de masa similar a la del Sol al final de su vida? A) Un agujero negro B) Una estrella de neutrones C) Una enana blanca D) Una supergigante roja. Responde solo con la letra.",
    "options": [
     "A) Un agujero negro",
     "B) Una estrella de neutrones",
     "C) Una enana blanca",
     "D) Una supergigante roja"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B",
     "D"
    ],
    "difficulty": "hard",
    "justification": "Britannica, 'white dwarf star': the end state of stars of about one solar mass."
   },
   {
    "id": "ciencias-proporcion-monohibrido",
    "kind": "choice",
    "prompt": "En un cruce entre dos individuos heterocigotos (Aa × Aa) para un gen con dominancia completa, ¿qué proporción fenotípica (dominante : recesivo) se espera en la descendencia? A) 1:1 B) 3:1 C) 1:2:1 D) 9:3:3:1. Responde solo con la letra.",
    "options": [
     "A) 1:1",
     "B) 3:1",
     "C) 1:2:1",
     "D) 9:3:3:1"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C",
     "D"
    ],
    "difficulty": "hard",
    "justification": "Britannica, 'Mendelism': a monohybrid cross of heterozygotes gives a 3:1 phenotypic ratio (1:2:1 is the genotypic ratio)."
   },
   {
    "id": "ciencias-simbolo-fe",
    "kind": "short",
    "prompt": "¿Qué elemento químico tiene el símbolo Fe? Responde solo con el nombre.",
    "options": [],
    "answer": "hierro",
    "accepted": [
     "hierro"
    ],
    "rejected": [
     "Fe",
     "flúor",
     "fósforo",
     "fermio"
    ],
    "difficulty": "easy",
    "justification": "IUPAC periodic table: Fe (from Latin ferrum) is iron, atomic number 26."
   },
   {
    "id": "ciencias-planeta-rojo",
    "kind": "short",
    "prompt": "¿Qué planeta del sistema solar es conocido como el planeta rojo? Responde solo con el nombre.",
    "options": [],
    "answer": "Marte",
    "accepted": [
     "Marte"
    ],
    "rejected": [
     "Mercurio",
     "Venus",
     "Júpiter"
    ],
    "difficulty": "easy",
    "justification": "NASA Solar System Exploration, 'Mars': called the Red Planet because of iron oxide on its surface."
   },
   {
    "id": "ciencias-celulas-oxigeno",
    "kind": "short",
    "prompt": "¿Qué células de la sangre transportan el oxígeno a los tejidos? Responde solo con el nombre.",
    "options": [],
    "answer": "glóbulos rojos",
    "accepted": [
     "glóbulos rojos",
     "glóbulo rojo",
     "eritrocitos",
     "eritrocito",
     "hematíes",
     "hematíe"
    ],
    "rejected": [
     "glóbulos blancos",
     "leucocitos",
     "plaquetas",
     "trombocitos",
     "hemoglobina"
    ],
    "difficulty": "easy",
    "justification": "Britannica, 'red blood cell': erythrocytes carry oxygen via hemoglobin."
   },
   {
    "id": "ciencias-galaxia-propia",
    "kind": "short",
    "prompt": "¿Cómo se llama la galaxia a la que pertenece el sistema solar? Responde solo con el nombre.",
    "options": [],
    "answer": "Vía Láctea",
    "accepted": [
     "Vía Láctea",
     "la Vía Láctea"
    ],
    "rejected": [
     "Andrómeda",
     "Triángulo",
     "Nube de Magallanes"
    ],
    "difficulty": "easy",
    "justification": "Britannica, 'Milky Way Galaxy': the galaxy containing the solar system."
   },
   {
    "id": "ciencias-autor-origen-especies",
    "kind": "short",
    "prompt": "¿Quién escribió «El origen de las especies» (1859), obra que expone la teoría de la evolución por selección natural? Responde solo con el nombre.",
    "options": [],
    "answer": "Charles Darwin",
    "accepted": [
     "Charles Darwin",
     "Darwin",
     "Charles Robert Darwin"
    ],
    "rejected": [
     "Alfred Russel Wallace",
     "Wallace",
     "Lamarck",
     "Mendel",
     "Erasmus Darwin"
    ],
    "difficulty": "easy",
    "justification": "Britannica, 'On the Origin of Species': written by Charles Darwin, published 1859. Grader must check rejected ('Erasmus Darwin') before substring-matching 'Darwin'."
   },
   {
    "id": "ciencias-gas-atmosfera",
    "kind": "short",
    "prompt": "¿Qué gas es el más abundante en la atmósfera terrestre? Responde solo con el nombre.",
    "options": [],
    "answer": "nitrógeno",
    "accepted": [
     "nitrógeno",
     "N2",
     "dinitrógeno"
    ],
    "rejected": [
     "oxígeno",
     "argón",
     "dióxido de carbono"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'atmosphere': nitrogen makes up about 78% of dry air by volume."
   },
   {
    "id": "ciencias-osmosis",
    "kind": "short",
    "prompt": "¿Cómo se llama el paso del agua a través de una membrana semipermeable desde la disolución menos concentrada hacia la más concentrada? Responde solo con la palabra.",
    "options": [],
    "answer": "ósmosis",
    "accepted": [
     "ósmosis",
     "osmosis"
    ],
    "rejected": [
     "ósmosis inversa",
     "difusión",
     "diálisis",
     "filtración"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'osmosis': passage of solvent through a semipermeable membrane toward the more concentrated solution."
   },
   {
    "id": "ciencias-sublimacion",
    "kind": "short",
    "prompt": "¿Cómo se llama el cambio de estado de sólido a gas sin pasar por el estado líquido? Responde solo con la palabra.",
    "options": [],
    "answer": "sublimación",
    "accepted": [
     "sublimación"
    ],
    "rejected": [
     "sublimación inversa",
     "deposición",
     "evaporación",
     "fusión",
     "condensación"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'sublimation': conversion of a solid directly into a gas. Grader must check rejected ('sublimación inversa') before substring-matching."
   },
   {
    "id": "ciencias-retina",
    "kind": "short",
    "prompt": "¿Cómo se llama la capa del ojo que contiene los fotorreceptores (conos y bastones)? Responde solo con el nombre.",
    "options": [],
    "answer": "retina",
    "accepted": [
     "retina",
     "la retina"
    ],
    "rejected": [
     "córnea",
     "cristalino",
     "iris",
     "pupila",
     "esclerótica"
    ],
    "difficulty": "medium",
    "justification": "Britannica, 'retina': the light-sensitive layer containing rods and cones."
   },
   {
    "id": "ciencias-copernico-heliocentrismo",
    "kind": "short",
    "prompt": "¿Qué astrónomo publicó en 1543 la obra «De revolutionibus orbium coelestium», que propone un modelo heliocéntrico del universo? Responde solo con el nombre.",
    "options": [],
    "answer": "Nicolás Copérnico",
    "accepted": [
     "Nicolás Copérnico",
     "Copérnico",
     "Nicolaus Copernicus",
     "Copernicus",
     "Mikołaj Kopernik"
    ],
    "rejected": [
     "Galileo",
     "Galileo Galilei",
     "Kepler",
     "Ptolomeo",
     "Tycho Brahe"
    ],
    "difficulty": "hard",
    "justification": "Britannica, 'Nicolaus Copernicus': published De revolutionibus orbium coelestium in 1543."
   },
   {
    "id": "ciencias-kepler-leyes",
    "kind": "short",
    "prompt": "¿Qué astrónomo formuló las tres leyes que describen el movimiento de los planetas en órbitas elípticas? Responde solo con el nombre.",
    "options": [],
    "answer": "Johannes Kepler",
    "accepted": [
     "Johannes Kepler",
     "Kepler",
     "Juan Kepler"
    ],
    "rejected": [
     "Copérnico",
     "Galileo",
     "Newton",
     "Tycho Brahe"
    ],
    "difficulty": "hard",
    "justification": "Britannica, 'Kepler's laws of planetary motion': formulated by Johannes Kepler (1609-1619)."
   },
   {
    "id": "ciencias-energia-sol",
    "kind": "short",
    "prompt": "¿Qué tipo de reacción nuclear produce la energía que emite el Sol? Responde solo con la palabra.",
    "options": [],
    "answer": "fusión",
    "accepted": [
     "fusión",
     "fusión nuclear",
     "fusión termonuclear"
    ],
    "rejected": [
     "fisión",
     "fisión nuclear",
     "combustión",
     "desintegración radiactiva"
    ],
    "difficulty": "hard",
    "justification": "Britannica, 'Sun': its energy comes from nuclear fusion of hydrogen into helium in the core."
   }
  ],
  "flagged": 1
 }
]
"""#
}
