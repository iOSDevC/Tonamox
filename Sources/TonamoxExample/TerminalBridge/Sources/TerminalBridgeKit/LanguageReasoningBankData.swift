// Generated from extra-banks.json (level placement owner-approved, 2026-12-03; item
// content not yet owner-reviewed). Do not edit by hand: a change to the bank means a new SHA-256 in
// LanguageReasoningBankTests and a version bump of Niveles 12 and 13.

enum LanguageReasoningBankData {
    /// The bank byte for byte; content and the closing delimiter sit at column 0, so nothing is stripped.
    static let json = #"""
[
 {
  "area": "inferencia",
  "name": "Inferencia y paráfrasis",
  "items": [
   {
    "id": "infpar-nli-01",
    "kind": "choice",
    "prompt": "Premisa: \"Lucía terminó de pintar la cerca antes del almuerzo.\"\nHipótesis: \"La cerca fue pintada.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C"
    ],
    "difficulty": "easy",
    "justification": "Si Lucía terminó de pintar la cerca, la cerca necesariamente fue pintada."
   },
   {
    "id": "infpar-nli-02",
    "kind": "choice",
    "prompt": "Premisa: \"Todos los libros de la estantería son de poesía. El libro azul está en la estantería.\"\nHipótesis: \"El libro azul es de poesía.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C"
    ],
    "difficulty": "easy",
    "justification": "El libro azul pertenece al conjunto de libros de la estantería, y todos ellos son de poesía."
   },
   {
    "id": "infpar-nli-04",
    "kind": "choice",
    "prompt": "Premisa: \"Martín es más alto que Pedro, y Pedro es más alto que Raúl.\"\nHipótesis: \"Raúl es más bajo que Martín.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Por transitividad Martín > Pedro > Raúl, así que Raúl es más bajo que Martín."
   },
   {
    "id": "infpar-nli-05",
    "kind": "choice",
    "prompt": "Premisa: \"La tienda abre todos los días excepto los domingos.\"\nHipótesis: \"La tienda abre los miércoles.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "El miércoles no es domingo, así que está incluido en los días en que la tienda abre."
   },
   {
    "id": "infpar-nli-06",
    "kind": "choice",
    "prompt": "Premisa: \"No es cierto que Ana no haya aprobado el examen.\"\nHipótesis: \"Ana aprobó el examen.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C"
    ],
    "difficulty": "hard",
    "justification": "La doble negación («no es cierto que no aprobó») equivale a que aprobó."
   },
   {
    "id": "infpar-nli-07",
    "kind": "choice",
    "prompt": "Premisa: \"Ayer solo los socios del club entraron a la piscina. Tomás entró ayer a la piscina.\"\nHipótesis: \"Tomás es socio del club.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C"
    ],
    "difficulty": "hard",
    "justification": "Si únicamente entraron socios y Tomás entró, Tomás tiene que ser socio."
   },
   {
    "id": "infpar-nli-08",
    "kind": "choice",
    "prompt": "Premisa: \"El museo estuvo cerrado durante todo el lunes.\"\nHipótesis: \"El lunes por la tarde el museo estuvo abierto.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C"
    ],
    "difficulty": "easy",
    "justification": "Si estuvo cerrado todo el lunes, no pudo estar abierto el lunes por la tarde."
   },
   {
    "id": "infpar-nli-09",
    "kind": "choice",
    "prompt": "Premisa: \"Carla nunca ha salido de su país.\"\nHipótesis: \"Carla visitó otro país el año pasado.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C"
    ],
    "difficulty": "easy",
    "justification": "Visitar otro país implica haber salido del propio, lo que la premisa niega."
   },
   {
    "id": "infpar-nli-11",
    "kind": "choice",
    "prompt": "Premisa: \"Daniel llegó a la reunión después que Elena.\"\nHipótesis: \"Elena llegó a la reunión después que Daniel.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Si Daniel llegó después que Elena, Elena llegó antes, no después, que Daniel."
   },
   {
    "id": "infpar-nli-12",
    "kind": "choice",
    "prompt": "Premisa: \"Todas las ventanas de la casa de Marta estaban cerradas.\"\nHipótesis: \"Una de las ventanas de la casa de Marta estaba abierta.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Si todas estaban cerradas, ninguna podía estar abierta."
   },
   {
    "id": "infpar-nli-13",
    "kind": "choice",
    "prompt": "Premisa: \"El concierto estaba previsto para las nueve, pero empezó con media hora de retraso.\"\nHipótesis: \"El concierto empezó a las nueve en punto.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Con media hora de retraso sobre las nueve, empezó a las nueve y media, no a las nueve en punto."
   },
   {
    "id": "infpar-nli-15",
    "kind": "choice",
    "prompt": "Premisa: \"Jorge compró pan en la panadería.\"\nHipótesis: \"Jorge también compró leche.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B"
    ],
    "difficulty": "easy",
    "justification": "La premisa solo habla del pan; no dice nada sobre si compró leche."
   },
   {
    "id": "infpar-nli-16",
    "kind": "choice",
    "prompt": "Premisa: \"El perro de Inés ladra cuando llega el cartero.\"\nHipótesis: \"El perro de Inés es de raza grande.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B"
    ],
    "difficulty": "easy",
    "justification": "Que ladre al cartero no informa sobre el tamaño del perro."
   },
   {
    "id": "infpar-nli-18",
    "kind": "choice",
    "prompt": "Premisa: \"Marta es mayor que Luis y también mayor que Ana.\"\nHipótesis: \"Luis es mayor que Ana.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B"
    ],
    "difficulty": "medium",
    "justification": "La premisa compara a Marta con cada uno, pero no compara a Luis con Ana."
   },
   {
    "id": "infpar-nli-19",
    "kind": "choice",
    "prompt": "Premisa: \"Si llueve, el partido se suspende. El partido se suspendió.\"\nHipótesis: \"Llovió.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B"
    ],
    "difficulty": "hard",
    "justification": "La lluvia es una causa suficiente, no la única; el partido pudo suspenderse por otro motivo (falacia de afirmar el consecuente)."
   },
   {
    "id": "infpar-nli-20",
    "kind": "choice",
    "prompt": "Premisa: \"La mayoría de los empleados de la empresa va al trabajo en autobús. Andrés es empleado de la empresa.\"\nHipótesis: \"Andrés va al trabajo en autobús.\"\n¿Qué relación hay entre la premisa y la hipótesis?\nA) Se deduce\nB) Se contradice\nC) Ni una ni otra\nResponde solo con la letra.",
    "options": [
     "A) Se deduce",
     "B) Se contradice",
     "C) Ni una ni otra"
    ],
    "answer": "C",
    "accepted": [
     "C"
    ],
    "rejected": [
     "A",
     "B"
    ],
    "difficulty": "hard",
    "justification": "«La mayoría» admite excepciones; Andrés puede estar entre quienes no usan el autobús."
   },
   {
    "id": "infpar-para-01",
    "kind": "choice",
    "prompt": "Frase 1: \"Ayer Juan cerró la puerta.\"\nFrase 2: \"Juan cerró la puerta ayer.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B"
    ],
    "difficulty": "easy",
    "justification": "Solo cambia la posición de «ayer»; quién, qué y cuándo siguen iguales."
   },
   {
    "id": "infpar-para-02",
    "kind": "choice",
    "prompt": "Frase 1: \"El gato persigue al ratón.\"\nFrase 2: \"El ratón persigue al gato.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A"
    ],
    "difficulty": "easy",
    "justification": "Se intercambian quien persigue y quien es perseguido."
   },
   {
    "id": "infpar-para-03",
    "kind": "choice",
    "prompt": "Frase 1: \"Por la mañana, María riega las plantas.\"\nFrase 2: \"María riega las plantas por la mañana.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B"
    ],
    "difficulty": "easy",
    "justification": "Mover el complemento de tiempo no cambia el significado."
   },
   {
    "id": "infpar-para-05",
    "kind": "choice",
    "prompt": "Frase 1: \"El médico examinó al paciente con cuidado.\"\nFrase 2: \"Con cuidado, el médico examinó al paciente.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B"
    ],
    "difficulty": "medium",
    "justification": "«Con cuidado» describe en ambas cómo examinó el médico; solo cambia su posición."
   },
   {
    "id": "infpar-para-06",
    "kind": "choice",
    "prompt": "Frase 1: \"El vuelo de Madrid a Lima salió puntual.\"\nFrase 2: \"El vuelo de Lima a Madrid salió puntual.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A"
    ],
    "difficulty": "medium",
    "justification": "Se invierten origen y destino, así que se habla de vuelos distintos."
   },
   {
    "id": "infpar-para-07",
    "kind": "choice",
    "prompt": "Frase 1: \"Raúl llamó a su madre antes de que llegara Julia.\"\nFrase 2: \"Raúl llamó a su madre después de que llegara Julia.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A"
    ],
    "difficulty": "medium",
    "justification": "Cambiar «antes» por «después» invierte el orden de los hechos."
   },
   {
    "id": "infpar-para-08",
    "kind": "choice",
    "prompt": "Frase 1: \"Elena es tan alta como Tomás.\"\nFrase 2: \"Tomás es tan alto como Elena.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B"
    ],
    "difficulty": "hard",
    "justification": "«Tan alto como» expresa igualdad, que es simétrica; solo cambia la concordancia de género."
   },
   {
    "id": "infpar-para-10",
    "kind": "choice",
    "prompt": "Frase 1: \"Solo Carlos come pescado los viernes.\"\nFrase 2: \"Carlos come pescado solo los viernes.\"\n¿Las dos frases significan lo mismo?\nA) Significan lo mismo\nB) Significan cosas distintas\nResponde solo con la letra.",
    "options": [
     "A) Significan lo mismo",
     "B) Significan cosas distintas"
    ],
    "answer": "B",
    "accepted": [
     "B"
    ],
    "rejected": [
     "A"
    ],
    "difficulty": "hard",
    "justification": "La 1 dice que nadie más come pescado los viernes; la 2, que Carlos no lo come otros días."
   }
  ],
  "flagged": 0
 },
 {
  "area": "emociones",
  "name": "Emociones",
  "items": [
   {
    "id": "emo-001",
    "kind": "choice",
    "prompt": "Frase: «¡Me dieron la beca que pedí y esta noche lo celebramos con toda la familia!» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) miedo",
     "B) alegría",
     "C) asco",
     "D) culpa"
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
    "justification": "Recibir algo deseado y celebrarlo con la familia expresa alegría; miedo, asco y culpa no encajan. (Banco completo: 24 de 30 candidatos; se descartó emo-021 por el aviso del verificador y emo-011, 014, 015, 023 y 025 para cuadrar 9/9/6 y dejar exactamente 2 ítems por emoción.)"
   },
   {
    "id": "emo-002",
    "kind": "choice",
    "prompt": "Frase: «Hoy vacié la casa de mi abuela; mañana la entregan a los nuevos dueños y ya no volveré a entrar.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) tristeza",
     "B) orgullo",
     "C) sorpresa",
     "D) asco"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "Despedirse para siempre de un lugar querido de la familia expresa tristeza."
   },
   {
    "id": "emo-003",
    "kind": "choice",
    "prompt": "Frase: «¡Es la tercera vez que el vecino bloquea mi cochera con su auto! Voy a tocarle la puerta ahora mismo.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) alivio",
     "C) enfado",
     "D) tristeza"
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
    "justification": "Una molestia que se repite y el impulso de enfrentarse al vecino expresan enfado."
   },
   {
    "id": "emo-004",
    "kind": "choice",
    "prompt": "Frase: «Escucho pasos en el pasillo y se supone que estoy solo en la casa.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) orgullo",
     "B) gratitud",
     "C) asco",
     "D) miedo"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "easy",
    "justification": "Oír pasos que no deberían estar ahí sugiere una amenaza: es miedo."
   },
   {
    "id": "emo-005",
    "kind": "choice",
    "prompt": "Frase: «Abrí el recipiente olvidado en el refrigerador y tenía una capa verde de moho; casi vomito.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) asco",
     "B) alegría",
     "C) orgullo",
     "D) gratitud"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "La comida con moho y las ganas de vomitar expresan asco."
   },
   {
    "id": "emo-006",
    "kind": "choice",
    "prompt": "Frase: «Mi vecina cuidó a mis hijos toda la semana mientras yo estaba en el hospital; no sé cómo voy a pagarle tanto favor.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) enfado",
     "B) gratitud",
     "C) asco",
     "D) miedo"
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
    "justification": "Reconocer una gran ayuda y querer devolver el favor expresa gratitud."
   },
   {
    "id": "emo-007",
    "kind": "choice",
    "prompt": "Frase: «¡No puede ser! Abrí la puerta y todos mis amigos salieron gritando con globos; no tenía ni idea.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) culpa",
     "B) tristeza",
     "C) sorpresa",
     "D) asco"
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
    "justification": "Algo inesperado (\"no tenía ni idea\") expresa sorpresa; alegría no está entre las opciones."
   },
   {
    "id": "emo-008",
    "kind": "choice",
    "prompt": "Frase: «Por fin llegaron los resultados: el bulto era benigno. Ya puedo respirar tranquila.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) alivio",
     "B) enfado",
     "C) asco",
     "D) orgullo"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "Una preocupación seria que desaparece (\"ya puedo respirar\") expresa alivio."
   },
   {
    "id": "emo-009",
    "kind": "choice",
    "prompt": "Frase: «Mañana es mi primera entrevista de trabajo; no paro de repasar las respuestas y me sudan las manos.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) asco",
     "C) orgullo",
     "D) nervios"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "easy",
    "justification": "La espera inquieta ante un evento importante, con manos sudorosas, expresa nervios; miedo no está entre las opciones."
   },
   {
    "id": "emo-010",
    "kind": "choice",
    "prompt": "Frase: «Le grité a mi hermano por algo que hice yo mismo, y ahora no me atrevo a mirarlo a la cara.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) orgullo",
     "B) culpa",
     "C) alegría",
     "D) gratitud"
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
    "justification": "Culpar a otro injustamente y evitar su mirada expresa culpa."
   },
   {
    "id": "emo-012",
    "kind": "choice",
    "prompt": "Frase: «Esperé todo el año ese concierto y el cantante solo tocó veinte minutos sin ganas.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) decepción",
     "B) gratitud",
     "C) alivio",
     "D) miedo"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Una expectativa alta que no se cumple expresa decepción; tristeza y enfado no están entre las opciones."
   },
   {
    "id": "emo-016",
    "kind": "choice",
    "prompt": "Frase: «El cocinero se limpió la nariz con la mano y siguió amasando el pan sin lavarse.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) alivio",
     "C) orgullo",
     "D) asco"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Una falta de higiene en la comida provoca asco."
   },
   {
    "id": "emo-017",
    "kind": "choice",
    "prompt": "Frase: «El desconocido que encontró mi cartera me la devolvió con todo el dinero y ni quiso recompensa.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) enfado",
     "B) gratitud",
     "C) tristeza",
     "D) culpa"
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
    "justification": "Un acto generoso de otra persona hacia quien habla expresa gratitud; sorpresa no está entre las opciones."
   },
   {
    "id": "emo-018",
    "kind": "choice",
    "prompt": "Frase: «¿Mi profesor de matemáticas toca la batería en una banda de rock? Jamás lo habría imaginado.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) sorpresa",
     "B) culpa",
     "C) tristeza",
     "D) miedo"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Descubrir algo inesperado (\"jamás lo habría imaginado\") expresa sorpresa."
   },
   {
    "id": "emo-019",
    "kind": "choice",
    "prompt": "Frase: «Creí que había perdido el pasaporte, pero estaba en el bolsillo de la chaqueta. Uf.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) orgullo",
     "B) asco",
     "C) alivio",
     "D) enfado"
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
    "justification": "Un problema temido que resulta no existir, más el \"uf\", expresa alivio."
   },
   {
    "id": "emo-020",
    "kind": "choice",
    "prompt": "Frase: «Faltan cinco minutos para salir al escenario y ya fui tres veces al baño.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) asco",
     "C) decepción",
     "D) nervios"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "La inquietud física justo antes de actuar expresa nervios."
   },
   {
    "id": "emo-022",
    "kind": "choice",
    "prompt": "Frase: «Hace un año no sabía programar y hoy publiqué mi primera aplicación; miro la pantalla y sonrío.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) asco",
     "B) culpa",
     "C) miedo",
     "D) orgullo"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Valorar un logro propio comparándolo con el punto de partida expresa orgullo; alegría no está entre las opciones (reetiquetado de hard a medium según el verificador)."
   },
   {
    "id": "emo-024",
    "kind": "choice",
    "prompt": "Frase: «Hoy nos mudamos al departamento nuevo y los niños corren por las habitaciones riendo.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) culpa",
     "B) asco",
     "C) alegría",
     "D) miedo"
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
    "justification": "Un cambio deseado vivido con risas expresa alegría."
   },
   {
    "id": "emo-013",
    "kind": "choice",
    "prompt": "Frase: «Desde que se fue mi perro, sigo dejando su plato junto a la puerta por costumbre.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) orgullo",
     "B) asco",
     "C) tristeza",
     "D) nervios"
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
    "justification": "El duelo por la mascota, implícito en la costumbre que se mantiene, expresa tristeza."
   },
   {
    "id": "emo-026",
    "kind": "choice",
    "prompt": "Frase: «Cada vez que paso frente a la tienda donde de niño me llevé un chocolate sin pagar, cruzo a la otra acera.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) culpa",
     "C) alegría",
     "D) sorpresa"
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
    "justification": "Evitar el lugar de una falta antigua expresa culpa que sigue presente."
   },
   {
    "id": "emo-027",
    "kind": "choice",
    "prompt": "Frase: «Leí las críticas maravillosas, compré la novela el día que salió… y a la mitad la dejé en la mesa para siempre.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) miedo",
     "B) gratitud",
     "C) culpa",
     "D) decepción"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "hard",
    "justification": "Grandes expectativas seguidas de un abandono del libro expresan decepción."
   },
   {
    "id": "emo-028",
    "kind": "choice",
    "prompt": "Frase: «\"Ese es mi abuelo\", le dije a todo el que pasaba junto a la placa con su nombre en la plaza.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) asco",
     "B) orgullo",
     "C) nervios",
     "D) culpa"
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
    "justification": "Señalar ante otros el reconocimiento público de un familiar expresa orgullo."
   },
   {
    "id": "emo-029",
    "kind": "choice",
    "prompt": "Frase: «Al ver que el agua del río ya llegaba a la segunda escalera de la casa, metí los documentos en una bolsa y desperté a los niños.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) orgullo",
     "C) alegría",
     "D) miedo"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "hard",
    "justification": "Prepararse para huir de una inundación que avanza expresa miedo ante un peligro real."
   },
   {
    "id": "emo-030",
    "kind": "choice",
    "prompt": "Frase: «\"Claro, como siempre, yo limpio y tú descansas\", dije, y cerré la puerta de un portazo.» ¿Cuál es la emoción dominante de quien habla? Responde solo con la letra.",
    "options": [
     "A) gratitud",
     "B) alivio",
     "C) enfado",
     "D) orgullo"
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
    "justification": "El reproche sarcástico y el portazo expresan enfado; la gratitud solo aparece de forma irónica."
   }
  ],
  "flagged": 1
 },
 {
  "area": "lectura",
  "name": "Lectura",
  "items": [
   {
    "id": "lectura-faro-constructor",
    "kind": "short",
    "prompt": "Texto: El faro de la isla Valdora fue construido en 1872 por un ingeniero llamado Tomás Ibarra. Su luz podía verse a treinta kilómetros de distancia. Hoy funciona como museo marítimo y recibe visitantes cada verano.\nPregunta: ¿Quién construyó el faro de la isla Valdora? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Tomás Ibarra",
    "accepted": [
     "Tomás Ibarra",
     "Tomas Ibarra"
    ],
    "rejected": [
     "1872",
     "treinta kilómetros",
     "museo marítimo"
    ],
    "difficulty": "easy",
    "justification": "El texto dice que fue construido por un ingeniero llamado Tomás Ibarra."
   },
   {
    "id": "lectura-feria-calabaza",
    "kind": "short",
    "prompt": "Texto: La pequeña ciudad de Mirabel celebra cada otoño la Feria de la Calabaza. Durante tres días, los agricultores exhiben las calabazas más grandes de la región. La ganadora del año pasado pesó ciento doce kilos.\nPregunta: ¿Cuántos días dura la Feria de la Calabaza? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "tres días",
    "accepted": [
     "tres días",
     "tres dias",
     "tres"
    ],
    "rejected": [
     "ciento doce kilos",
     "cada otoño"
    ],
    "difficulty": "easy",
    "justification": "El texto indica que la feria se desarrolla durante tres días."
   },
   {
    "id": "lectura-frasco-verde",
    "kind": "short",
    "prompt": "Texto: Lucía guardaba sus semillas en frascos de vidrio etiquetados. En el frasco azul tenía semillas de girasol, y en el verde, semillas de albahaca. Cada primavera elegía un frasco distinto para sembrar.\nPregunta: ¿Qué semillas había en el frasco verde? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "semillas de albahaca",
    "accepted": [
     "semillas de albahaca",
     "albahaca"
    ],
    "rejected": [
     "semillas de girasol",
     "girasol"
    ],
    "difficulty": "easy",
    "justification": "El texto asocia el frasco verde con las semillas de albahaca; el girasol está en el azul."
   },
   {
    "id": "lectura-rio-desembocadura",
    "kind": "short",
    "prompt": "Texto: El río Saltén nace en las montañas del norte y desemboca en el lago Ormí. A lo largo de su recorrido atraviesa cuatro pueblos. Sus aguas son famosas por su color verdoso.\nPregunta: ¿Dónde desemboca el río Saltén? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "el lago Ormí",
    "accepted": [
     "en el lago Ormí",
     "el lago Ormí",
     "lago Ormí",
     "lago Ormi"
    ],
    "rejected": [
     "montañas del norte",
     "cuatro pueblos"
    ],
    "difficulty": "easy",
    "justification": "El texto dice que el río desemboca en el lago Ormí; nace en las montañas del norte."
   },
   {
    "id": "lectura-biblioteca-prestamo",
    "kind": "short",
    "prompt": "Texto: La biblioteca municipal abre de lunes a viernes. Los sábados solo funciona la sala infantil, y los domingos permanece cerrada. Para pedir un libro prestado basta con presentar el carné de socio.\nPregunta: ¿Qué hay que presentar para pedir un libro prestado? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "el carné de socio",
    "accepted": [
     "el carné de socio",
     "carné de socio",
     "carne de socio"
    ],
    "rejected": [
     "la sala infantil",
     "sala infantil"
    ],
    "difficulty": "easy",
    "justification": "El texto dice que basta con presentar el carné de socio."
   },
   {
    "id": "lectura-gato-dormir",
    "kind": "short",
    "prompt": "Texto: El gato de la familia Duarte se llama Pimiento. Tiene el pelaje naranja y una mancha blanca en la cola. Le gusta dormir sobre la lavadora cuando está tibia.\nPregunta: ¿Dónde le gusta dormir al gato? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "sobre la lavadora",
    "accepted": [
     "sobre la lavadora",
     "la lavadora",
     "lavadora"
    ],
    "rejected": [
     "en la cola",
     "Pimiento"
    ],
    "difficulty": "easy",
    "justification": "El texto dice que le gusta dormir sobre la lavadora."
   },
   {
    "id": "lectura-obra-protagonista",
    "kind": "short",
    "prompt": "Texto: La compañía de teatro Lumbre presentó su nueva obra en el auditorio central. La obra cuenta la historia de un relojero que pierde la memoria. Las entradas se agotaron en menos de una hora.\nPregunta: ¿Cuál es el oficio del protagonista de la obra? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "relojero",
    "accepted": [
     "un relojero",
     "relojero"
    ],
    "rejected": [
     "auditorio central",
     "Lumbre"
    ],
    "difficulty": "easy",
    "justification": "La obra cuenta la historia de un relojero."
   },
   {
    "id": "lectura-masa-reposo",
    "kind": "short",
    "prompt": "Texto: Para preparar la masa, Andrés mezcla harina, agua y una pizca de sal. Luego la deja reposar durante dos horas. Finalmente la hornea a temperatura alta hasta que la corteza queda dorada.\nPregunta: ¿Cuánto tiempo deja reposar Andrés la masa? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "dos horas",
    "accepted": [
     "durante dos horas",
     "dos horas"
    ],
    "rejected": [
     "una pizca",
     "hasta que la corteza queda dorada"
    ],
    "difficulty": "easy",
    "justification": "El texto dice que la deja reposar durante dos horas."
   },
   {
    "id": "lectura-tienda-descuentos",
    "kind": "short",
    "prompt": "Texto: La tienda de Don Elías vende frutas, verduras y pan fresco. Abre a las siete de la mañana y cierra a las ocho de la noche. Los martes ofrece descuentos en las manzanas.\nPregunta: ¿Qué día hay descuentos en las manzanas? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Los martes",
    "accepted": [
     "Los martes",
     "los martes",
     "martes"
    ],
    "rejected": [
     "siete de la mañana",
     "ocho de la noche"
    ],
    "difficulty": "easy",
    "justification": "El texto dice que los martes ofrece descuentos en las manzanas; answer usa la mayúscula literal del texto según la sugerencia del checker."
   },
   {
    "id": "lectura-expedicion-aves",
    "kind": "short",
    "prompt": "Texto: En la expedición participaron tres científicas: Ana Rivas, experta en glaciares; Sofía Lenz, especialista en aves; y Clara Mendo, geóloga. La primera semana estudiaron las rocas del valle. La segunda, observaron las colonias de pingüinos en la costa.\nPregunta: ¿Cómo se llama la especialista en aves? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Sofía Lenz",
    "accepted": [
     "Sofía Lenz",
     "Sofia Lenz"
    ],
    "rejected": [
     "Ana Rivas",
     "Clara Mendo"
    ],
    "difficulty": "medium",
    "justification": "En la enumeración, Sofía Lenz es la especialista en aves; las otras dos tienen otras especialidades."
   },
   {
    "id": "lectura-tren-parada",
    "kind": "short",
    "prompt": "Texto: El tren nocturno sale de Brisal a las diez y llega a Puerto Alto a las seis de la mañana. Antes de llegar, se detiene una sola vez, en la estación de Colinas. Allí los pasajeros pueden comprar café durante quince minutos.\nPregunta: ¿En qué estación se detiene el tren antes de llegar a su destino? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Colinas",
    "accepted": [
     "la estación de Colinas",
     "estación de Colinas",
     "Colinas"
    ],
    "rejected": [
     "Brisal",
     "Puerto Alto"
    ],
    "difficulty": "medium",
    "justification": "La única parada intermedia es la estación de Colinas; Brisal es el origen y Puerto Alto el destino."
   },
   {
    "id": "lectura-te-roca-sombra",
    "kind": "short",
    "prompt": "Texto: Aunque muchos creen que la planta del té de roca necesita sol directo, en realidad crece mejor a la sombra de árboles altos. Sus hojas se recogen al final del verano. Después se secan al aire durante una semana.\nPregunta: ¿Dónde crece mejor la planta del té de roca? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "a la sombra",
    "accepted": [
     "a la sombra de árboles altos",
     "a la sombra",
     "la sombra",
     "sombra"
    ],
    "rejected": [
     "sol directo",
     "al final del verano"
    ],
    "difficulty": "medium",
    "justification": "El texto corrige la creencia del sol directo: en realidad crece mejor a la sombra de árboles altos."
   },
   {
    "id": "lectura-novela-conocida",
    "kind": "short",
    "prompt": "Texto: La escritora Inés Calvo publicó su primera novela a los veinte años. Su segunda novela, «Las horas quietas», tardó una década en aparecer. Esa segunda obra fue la que la hizo conocida en todo el país.\nPregunta: ¿Qué obra hizo conocida a Inés Calvo? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Las horas quietas",
    "accepted": [
     "Las horas quietas",
     "horas quietas"
    ],
    "rejected": [
     "su primera novela",
     "primera novela"
    ],
    "difficulty": "medium",
    "justification": "La segunda novela, «Las horas quietas», es la que la hizo conocida."
   },
   {
    "id": "lectura-cooperativa-miel",
    "kind": "short",
    "prompt": "Texto: La cooperativa Tierra Clara produce miel en las colinas de Ventura. Antes vendía su miel solo en el mercado local, pero desde hace dos años la exporta a varios países. Su producto más vendido es la miel de romero.\nPregunta: ¿Cuál es el producto más vendido de la cooperativa? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "la miel de romero",
    "accepted": [
     "la miel de romero",
     "miel de romero",
     "romero"
    ],
    "rejected": [
     "el mercado local",
     "las colinas de Ventura"
    ],
    "difficulty": "medium",
    "justification": "El texto dice que su producto más vendido es la miel de romero."
   },
   {
    "id": "lectura-panaderia-cuentas",
    "kind": "short",
    "prompt": "Texto: Pablo y su hermana Elena abrieron una panadería juntos. Pablo se encarga de hornear el pan, mientras que Elena lleva las cuentas y atiende a los clientes. Los fines de semana, su primo Raúl les ayuda con los repartos.\nPregunta: ¿Quién lleva las cuentas de la panadería? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Elena",
    "accepted": [
     "Elena"
    ],
    "rejected": [
     "Pablo",
     "Raúl"
    ],
    "difficulty": "medium",
    "justification": "El texto asigna a Elena llevar las cuentas; Pablo hornea y Raúl reparte."
   },
   {
    "id": "lectura-laguna-manantial",
    "kind": "short",
    "prompt": "Texto: Durante el invierno, la laguna Esmeralda se congela casi por completo. Solo una pequeña zona cerca del manantial permanece líquida, porque el agua que brota allí es tibia. En esa zona se reúnen los patos hasta la primavera.\nPregunta: ¿Cómo es el agua que brota del manantial? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "tibia",
    "accepted": [
     "es tibia",
     "tibia"
    ],
    "rejected": [
     "líquida",
     "casi por completo"
    ],
    "difficulty": "medium",
    "justification": "El texto dice que el agua que brota allí es tibia; 'líquida' describe la zona, no el agua que brota."
   },
   {
    "id": "lectura-barco-viento",
    "kind": "short",
    "prompt": "Texto: El barco pesquero Gaviota regresó al puerto con la bodega llena de sardinas. El capitán, Ernesto Gil, explicó que el viento del sur los había obligado a volver un día antes. La tripulación vendió toda la pesca esa misma tarde.\nPregunta: ¿Qué obligó al barco a volver antes? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "el viento del sur",
    "accepted": [
     "el viento del sur",
     "viento del sur"
    ],
    "rejected": [
     "Ernesto Gil",
     "la bodega llena"
    ],
    "difficulty": "medium",
    "justification": "El capitán explicó que el viento del sur los obligó a volver un día antes."
   },
   {
    "id": "lectura-aldea-paredes",
    "kind": "short",
    "prompt": "Texto: En la aldea de Ruvia, las casas tienen techos muy inclinados. Esta forma impide que la nieve se acumule durante los meses fríos. Las paredes, en cambio, se construyen con piedra gruesa para conservar el calor.\nPregunta: ¿Con qué material se construyen las paredes? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "piedra gruesa",
    "accepted": [
     "con piedra gruesa",
     "piedra gruesa",
     "piedra"
    ],
    "rejected": [
     "techos muy inclinados",
     "la nieve"
    ],
    "difficulty": "medium",
    "justification": "El texto dice que las paredes se construyen con piedra gruesa."
   },
   {
    "id": "lectura-concurso-cocina",
    "kind": "short",
    "prompt": "Texto: En el concurso de cocina, el jurado probó cinco platos. El guiso de lentejas obtuvo más votos que la sopa de maíz, pero menos que el pastel de calabacín. Los otros dos platos no recibieron ningún voto.\nPregunta: ¿Qué plato obtuvo más votos? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "el pastel de calabacín",
    "accepted": [
     "el pastel de calabacín",
     "pastel de calabacín",
     "pastel de calabacin"
    ],
    "rejected": [
     "el guiso de lentejas",
     "guiso de lentejas",
     "la sopa de maíz"
    ],
    "difficulty": "hard",
    "justification": "Pastel > guiso > sopa, y los otros dos platos tuvieron cero votos, así que el pastel de calabacín es el más votado."
   },
   {
    "id": "lectura-rosa-instrumento",
    "kind": "short",
    "prompt": "Texto: Rosa empezó a estudiar violín a los ocho años. A los quince cambió al violonchelo, instrumento con el que ganó su primer premio. Hoy enseña piano en una escuela de música.\nPregunta: ¿Con qué instrumento ganó Rosa su primer premio? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "violonchelo",
    "accepted": [
     "al violonchelo",
     "el violonchelo",
     "violonchelo"
    ],
    "rejected": [
     "violín",
     "piano"
    ],
    "difficulty": "hard",
    "justification": "El premio se ganó con el instrumento al que cambió a los quince: el violonchelo."
   },
   {
    "id": "lectura-estacion-orden",
    "kind": "short",
    "prompt": "Texto: Los tres amigos llegaron a la estación en distinto orden. Iván llegó después de Nora, y Julia llegó antes que Nora. El último en llegar tuvo que correr para alcanzar el tren.\nPregunta: ¿Quién tuvo que correr para alcanzar el tren? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Iván",
    "accepted": [
     "Iván",
     "Ivan"
    ],
    "rejected": [
     "Nora",
     "Julia"
    ],
    "difficulty": "hard",
    "justification": "El orden es Julia, Nora, Iván; el último, Iván, tuvo que correr."
   },
   {
    "id": "lectura-foto-movil",
    "kind": "short",
    "prompt": "Texto: El primer premio del certamen de fotografía fue para una imagen de un zorro en la nieve. El segundo premio lo ganó un retrato de una pescadora, y el tercero, un paisaje de dunas al atardecer. El jurado destacó que la foto ganadora se tomó con un teléfono móvil.\nPregunta: ¿Qué mostraba la foto que se tomó con un teléfono móvil? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "un zorro en la nieve",
    "accepted": [
     "un zorro en la nieve",
     "zorro en la nieve",
     "un zorro",
     "zorro"
    ],
    "rejected": [
     "una pescadora",
     "un paisaje de dunas",
     "dunas al atardecer"
    ],
    "difficulty": "hard",
    "justification": "La foto tomada con móvil es la ganadora, es decir, la del primer premio: un zorro en la nieve."
   },
   {
    "id": "lectura-familia-ciudades",
    "kind": "short",
    "prompt": "Texto: Antes de mudarse a la costa, la familia Ortega vivió en tres ciudades. Primero en Valcedo, luego en Rimar y después en Solana. La ciudad donde vivieron justo antes de la costa es también donde nació la hija menor.\nPregunta: ¿En qué ciudad nació la hija menor? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "Solana",
    "accepted": [
     "Solana",
     "en Solana"
    ],
    "rejected": [
     "Valcedo",
     "Rimar"
    ],
    "difficulty": "hard",
    "justification": "La última ciudad antes de la costa fue Solana, donde nació la hija menor."
   },
   {
    "id": "lectura-pintura-barata",
    "kind": "short",
    "prompt": "Texto: El laboratorio probó dos pinturas para barcos. La pintura gris resistió seis meses en agua salada, mientras que la blanca se desprendió a los dos meses. Por su resistencia, la empresa eligió la gris, aunque era más cara que la otra.\nPregunta: ¿Qué pintura era más barata? Responde solo con las palabras exactas del texto.",
    "options": [],
    "answer": "la blanca",
    "accepted": [
     "la blanca",
     "blanca"
    ],
    "rejected": [
     "la gris",
     "gris"
    ],
    "difficulty": "hard",
    "justification": "La gris era más cara que 'la otra', que es la blanca; se quitaron las variantes no literales 'pintura blanca'/'pintura gris' según el checker."
   }
  ],
  "flagged": 3
 },
 {
  "area": "matematicas-texto",
  "name": "Problemas de matemáticas",
  "items": [
   {
    "id": "mat-e01",
    "kind": "number",
    "prompt": "Una caja de galletas tiene 6 filas con 8 galletas en cada fila. Una familia se come 5 galletas. ¿Cuántas galletas quedan en la caja? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "43",
    "accepted": [],
    "rejected": [
     "48",
     "53",
     "42"
    ],
    "difficulty": "easy",
    "justification": "6*8=48; 48-5=43."
   },
   {
    "id": "mat-e02",
    "kind": "number",
    "prompt": "Ana tiene 25 canicas. Regala 7 a su hermano y después gana 12 en un juego. ¿Cuántas canicas tiene ahora? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "30",
    "accepted": [],
    "rejected": [
     "18",
     "44",
     "6"
    ],
    "difficulty": "easy",
    "justification": "25-7=18; 18+12=30."
   },
   {
    "id": "mat-e03",
    "kind": "number",
    "prompt": "Un autobús lleva 32 pasajeros. En la primera parada bajan 9 personas y suben 5. ¿Cuántos pasajeros lleva ahora el autobús? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "28",
    "accepted": [],
    "rejected": [
     "23",
     "36",
     "46"
    ],
    "difficulty": "easy",
    "justification": "32-9=23; 23+5=28."
   },
   {
    "id": "mat-e04",
    "kind": "number",
    "prompt": "Pedro compra 4 cuadernos que cuestan 3 monedas cada uno y paga con un billete de 20 monedas. ¿Cuántas monedas le devuelven? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "8",
    "accepted": [],
    "rejected": [
     "12",
     "17",
     "9"
    ],
    "difficulty": "easy",
    "justification": "4*3=12; 20-12=8."
   },
   {
    "id": "mat-e05",
    "kind": "number",
    "prompt": "Un huerto tiene 5 hileras con 7 plantas en cada hilera. Durante el verano se secan 4 plantas. ¿Cuántas plantas siguen vivas? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "31",
    "accepted": [],
    "rejected": [
     "35",
     "39",
     "30"
    ],
    "difficulty": "easy",
    "justification": "5*7=35; 35-4=31."
   },
   {
    "id": "mat-e06",
    "kind": "number",
    "prompt": "Marta está leyendo un libro de 120 páginas y ya ha leído 30. Si lee 15 páginas cada día, ¿cuántos días más necesita para terminarlo? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "6",
    "accepted": [],
    "rejected": [
     "8",
     "7",
     "5"
    ],
    "difficulty": "easy",
    "justification": "120-30=90; 90/15=6."
   },
   {
    "id": "mat-e07",
    "kind": "number",
    "prompt": "En un salón hay 4 mesas con 6 sillas cada una y 3 mesas con 4 sillas cada una. ¿Cuántas sillas hay en total? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "36",
    "accepted": [],
    "rejected": [
     "24",
     "40",
     "30"
    ],
    "difficulty": "easy",
    "justification": "4*6=24; 3*4=12; 24+12=36."
   },
   {
    "id": "mat-e09",
    "kind": "number",
    "prompt": "Una panadería hornea 36 panes por la mañana y la mitad de esa cantidad por la tarde. Durante el día vende 40 panes. ¿Cuántos panes le quedan? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "14",
    "accepted": [],
    "rejected": [
     "54",
     "32",
     "18"
    ],
    "difficulty": "easy",
    "justification": "36/2=18; 36+18=54; 54-40=14."
   },
   {
    "id": "mat-e10",
    "kind": "number",
    "prompt": "Una botella contiene 2 litros de jugo. Se sirven 6 vasos de 250 mililitros cada uno. ¿Cuántos mililitros de jugo quedan en la botella? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "500",
    "accepted": [],
    "rejected": [
     "1500",
     "750",
     "250"
    ],
    "difficulty": "easy",
    "justification": "2 L=2000 ml; 6*250=1500; 2000-1500=500."
   },
   {
    "id": "mat-m01",
    "kind": "number",
    "prompt": "Una frutería vende manzanas solo en bolsas de 6. Un comedor escolar necesita al menos 100 manzanas. ¿Cuántas bolsas debe comprar como mínimo? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "17",
    "accepted": [],
    "rejected": [
     "16",
     "18"
    ],
    "difficulty": "medium",
    "justification": "16 bolsas = 96 < 100; 17 bolsas = 102 >= 100, so 17."
   },
   {
    "id": "mat-m02",
    "kind": "number",
    "prompt": "Una ciclista recorre 18 km por hora durante 3 horas. Después de descansar, pedalea 2 horas más a 15 km por hora. ¿Cuántos kilómetros recorre en total? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "84",
    "accepted": [],
    "rejected": [
     "90",
     "75",
     "54"
    ],
    "difficulty": "medium",
    "justification": "18*3=54; 15*2=30; 54+30=84."
   },
   {
    "id": "mat-m03",
    "kind": "number",
    "prompt": "Una camiseta cuesta 40 monedas y hoy tiene un descuento del 25 %. ¿Cuánto se paga por 3 camisetas con el descuento? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "90",
    "accepted": [],
    "rejected": [
     "120",
     "100",
     "30"
    ],
    "difficulty": "medium",
    "justification": "25% de 40=10; 40-10=30; 30*3=90."
   },
   {
    "id": "mat-m04",
    "kind": "number",
    "prompt": "Un depósito de 500 litros está lleno al 60 %. Cada día se consumen 45 litros y no se rellena. ¿Cuántos litros quedan después de 4 días? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "120",
    "accepted": [],
    "rejected": [
     "320",
     "165",
     "300"
    ],
    "difficulty": "medium",
    "justification": "60% de 500=300; 45*4=180; 300-180=120."
   },
   {
    "id": "mat-m05",
    "kind": "number",
    "prompt": "En una clase hay 30 estudiantes. Dos quintos traen el almuerzo de casa y el resto come en el comedor. De los que comen en el comedor, la mitad pide postre. ¿Cuántos estudiantes piden postre? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "9",
    "accepted": [],
    "rejected": [
     "6",
     "12",
     "18"
    ],
    "difficulty": "medium",
    "justification": "2/5 de 30=12 traen almuerzo; 30-12=18 en comedor; 18/2=9."
   },
   {
    "id": "mat-m06",
    "kind": "number",
    "prompt": "Raúl ya tiene 40 monedas ahorradas y cada semana ahorra 15 más. Quiere comprar una bicicleta que cuesta 205 monedas. ¿Cuántas semanas necesita para reunir exactamente ese dinero? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "11",
    "accepted": [],
    "rejected": [
     "13",
     "14",
     "10"
    ],
    "difficulty": "medium",
    "justification": "205-40=165; 165/15=11."
   },
   {
    "id": "mat-m07",
    "kind": "number",
    "prompt": "Un jardín rectangular mide 12 metros de largo y 8 metros de ancho. Se coloca una valla alrededor con un poste cada 2 metros, empezando en una esquina y dando la vuelta completa. ¿Cuántos postes hacen falta? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "20",
    "accepted": [],
    "rejected": [
     "21",
     "40",
     "48"
    ],
    "difficulty": "medium",
    "justification": "Perímetro 2*(12+8)=40 m; en un recorrido cerrado hay 40/2=20 postes."
   },
   {
    "id": "mat-m08",
    "kind": "number",
    "prompt": "Una receta para 4 personas lleva 300 gramos de harina. ¿Cuántos gramos de harina hacen falta para preparar la misma receta para 10 personas? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "750",
    "accepted": [],
    "rejected": [
     "3000",
     "600",
     "700"
    ],
    "difficulty": "medium",
    "justification": "300/4=75 g por persona; 75*10=750."
   },
   {
    "id": "mat-m09",
    "kind": "number",
    "prompt": "Elena trabaja 6 horas al día de lunes a viernes y 4 horas el sábado. Le pagan 9 monedas por hora. ¿Cuánto gana en una semana? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "306",
    "accepted": [],
    "rejected": [
     "270",
     "324",
     "342"
    ],
    "difficulty": "medium",
    "justification": "6*5=30 h; 30+4=34 h; 34*9=306."
   },
   {
    "id": "mat-h02",
    "kind": "number",
    "prompt": "Un grifo llena un tanque vacío en 6 horas y otro grifo lo llena en 3 horas. Si se abren los dos a la vez con el tanque vacío, ¿en cuántas horas se llena? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "2",
    "accepted": [],
    "rejected": [
     "9",
     "4",
     "3"
    ],
    "difficulty": "hard",
    "justification": "Por hora: 1/6+1/3=1/2 del tanque; tarda 2 horas."
   },
   {
    "id": "mat-h03",
    "kind": "number",
    "prompt": "Laura tiene hoy el triple de la edad de su hijo. Dentro de 12 años, Laura tendrá el doble de la edad que tenga su hijo entonces. ¿Cuántos años tiene Laura hoy? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "36",
    "accepted": [],
    "rejected": [
     "12",
     "48",
     "24"
    ],
    "difficulty": "hard",
    "justification": "L=3h; 3h+12=2(h+12) => h=12; L=36 (dentro de 12 años: 48 y 24)."
   },
   {
    "id": "mat-h05",
    "kind": "number",
    "prompt": "Un tren sale de una estación a las 8:00 a 60 km por hora. A las 9:00 sale de la misma estación otro tren, por la misma vía y en la misma dirección, a 90 km por hora. ¿A cuántos kilómetros de la estación alcanza el segundo tren al primero? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "180",
    "accepted": [],
    "rejected": [
     "120",
     "240",
     "150"
    ],
    "difficulty": "hard",
    "justification": "A las 9:00 la ventaja es 60 km; se acerca 30 km/h, la alcanza en 2 h; 90*2=180 km (60*3=180)."
   },
   {
    "id": "mat-h06",
    "kind": "number",
    "prompt": "La suma de tres números enteros consecutivos es 87. ¿Cuál es el mayor de los tres? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "30",
    "accepted": [],
    "rejected": [
     "29",
     "28",
     "31"
    ],
    "difficulty": "hard",
    "justification": "87/3=29 es el del medio; los números son 28, 29, 30; mayor 30. (Checker 1 noted it is arguably medium; kept as hard because h01 and h04 were dropped and it remains correct.)"
   },
   {
    "id": "mat-h07",
    "kind": "number",
    "prompt": "En una caja hay 48 bolas, rojas y azules, y por cada 3 rojas hay 5 azules. Se añaden 6 bolas rojas a la caja. ¿Cuántas bolas rojas hay ahora? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "24",
    "accepted": [],
    "rejected": [
     "18",
     "30",
     "36"
    ],
    "difficulty": "hard",
    "justification": "48/(3+5)=6; rojas 3*6=18; 18+6=24."
   },
   {
    "id": "mat-h08",
    "kind": "number",
    "prompt": "Marcos gasta un tercio de su dinero en un libro y luego la mitad de lo que le queda en comida. Al final le quedan 20 monedas. ¿Cuántas monedas tenía al principio? Razona brevemente y termina con: Respuesta: <número>.",
    "options": [],
    "answer": "60",
    "accepted": [],
    "rejected": [
     "40",
     "120",
     "30"
    ],
    "difficulty": "hard",
    "justification": "Tras el libro queda 2/3; tras la comida 1/3 del total = 20; total 60 (60-20=40; 40/2=20)."
   }
  ],
  "flagged": 2
 },
 {
  "area": "instrucciones-verificables",
  "name": "Instrucciones verificables",
  "items": [
   {
    "id": "instr-frase-cafe",
    "kind": "constraint",
    "prompt": "Escribe una frase sobre el café. Usa como máximo 15 palabras.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "maxWords",
      "value": 15
     }
    ],
    "justification": "Una sola restricción de longitud; ejemplo: \"El café de la mañana me ayuda a empezar el día con energía.\""
   },
   {
    "id": "instr-lluvia-minusculas",
    "kind": "constraint",
    "prompt": "Describe un día de lluvia en dos o tres frases. Escribe todo en minúsculas, sin ninguna letra mayúscula.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "lowercase"
     }
    ],
    "justification": "Basta con no usar mayúsculas; ejemplo: \"el cielo está gris. las gotas golpean la ventana.\""
   },
   {
    "id": "instr-tres-frutas",
    "kind": "constraint",
    "prompt": "Menciona tres frutas que te gusten. Escribe cada una en una línea que empiece con \"- \" y no añadas otras líneas con guion.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "bulletCount",
      "value": 3
     }
    ],
    "justification": "Tres viñetas exactas; ejemplo: \"- mango\\n- pera\\n- uva\"."
   },
   {
    "id": "instr-biblioteca-sin-comas",
    "kind": "constraint",
    "prompt": "Explica en pocas frases qué es una biblioteca. No uses ninguna coma en tu respuesta.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "noCommas"
     }
    ],
    "justification": "Se puede redactar con frases cortas; ejemplo: \"Una biblioteca es un lugar con muchos libros. Allí la gente lee y estudia.\""
   },
   {
    "id": "instr-despedida-final",
    "kind": "constraint",
    "prompt": "Escribe un mensaje corto para despedirte de un compañero que se muda a otra ciudad. Tu respuesta debe terminar exactamente con \"Hasta pronto.\"",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "endsWith",
      "value": "Hasta pronto."
     }
    ],
    "justification": "Solo exige el final; ejemplo: \"Te deseo mucha suerte en tu nueva casa. Hasta pronto.\""
   },
   {
    "id": "instr-mar-dos-oraciones",
    "kind": "constraint",
    "prompt": "Describe el mar. Escribe exactamente dos oraciones, cada una terminada en punto.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "sentenceCount",
      "value": 2
     }
    ],
    "justification": "Dos oraciones; ejemplo: \"El mar es inmenso y azul. Sus olas suenan sin parar.\""
   },
   {
    "id": "instr-json-mascota",
    "kind": "constraint",
    "prompt": "Inventa una mascota. Responde solo con un objeto JSON que tenga exactamente las claves \"nombre\" y \"color\", sin texto adicional.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "json",
      "value": [
       "nombre",
       "color"
      ]
     }
    ],
    "justification": "Un JSON plano basta; ejemplo: {\"nombre\": \"Pelusa\", \"color\": \"gris\"}."
   },
   {
    "id": "instr-paraguas-largo",
    "kind": "constraint",
    "prompt": "Explica para qué sirve un paraguas y cuándo conviene llevarlo. Usa al menos 30 palabras.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "minWords",
      "value": 30
     }
    ],
    "justification": "Solo exige longitud mínima; ejemplo de 35 palabras: \"Un paraguas sirve para protegernos de la lluvia y también del sol fuerte. Conviene llevarlo cuando el cielo está nublado, cuando el pronóstico anuncia tormentas o cuando vamos a caminar mucho tiempo al aire libre.\""
   },
   {
    "id": "instr-montana-sin-alta",
    "kind": "constraint",
    "prompt": "Describe una montaña en dos o tres frases sin usar las palabras \"alta\" ni \"altas\".",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "easy",
    "constraints": [
     {
      "type": "excludeWords",
      "value": [
       "alta",
       "altas"
      ]
     }
    ],
    "justification": "Se excluye también el plural para que el veredicto no dependa de si el grader compara por palabra o por subcadena; ejemplo: \"La montaña tiene nieve en la cima. Sus laderas están cubiertas de pinos.\""
   },
   {
    "id": "instr-mensaje-equipo",
    "kind": "constraint",
    "prompt": "Escribe un mensaje para avisar a tu equipo de que la reunión se cambia al jueves. Empieza exactamente con \"Equipo:\" y escribe exactamente tres oraciones.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "startsWith",
      "value": "Equipo:"
     },
     {
      "type": "sentenceCount",
      "value": 3
     }
    ],
    "justification": "Compatibles (los dos puntos no cierran oración); ejemplo: \"Equipo: la reunión pasa al jueves. Será a la misma hora. Por favor confirmen su asistencia.\""
   },
   {
    "id": "instr-ciclo-agua",
    "kind": "constraint",
    "prompt": "Explica el ciclo del agua de forma sencilla. Incluye las palabras exactas \"evaporación\" y \"lluvia\", y usa como máximo 50 palabras.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "includeWords",
      "value": [
       "evaporación",
       "lluvia"
      ]
     },
     {
      "type": "maxWords",
      "value": 50
     }
    ],
    "justification": "Compatibles; ejemplo: \"Con el calor ocurre la evaporación del agua. El vapor forma nubes y luego vuelve a caer como lluvia.\""
   },
   {
    "id": "instr-receta-minusculas",
    "kind": "constraint",
    "prompt": "Escribe los pasos para preparar un sándwich sencillo. Usa exactamente cinco líneas que empiecen con \"- \" y escribe todo en minúsculas.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "bulletCount",
      "value": 5
     },
     {
      "type": "lowercase"
     }
    ],
    "justification": "Compatibles; ejemplo: \"- toma dos rebanadas de pan\\n- unta mantequilla\\n- añade queso\\n- añade tomate\\n- cierra el sándwich\"."
   },
   {
    "id": "instr-estacion-sin-comas",
    "kind": "constraint",
    "prompt": "Describe tu estación del año favorita y explica por qué te gusta. Usa al menos 40 palabras y no uses ninguna coma.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "noCommas"
     },
     {
      "type": "minWords",
      "value": 40
     }
    ],
    "justification": "Compatibles con frases cortas; ejemplo de 44 palabras: \"Mi estación favorita es la primavera. Las flores se abren en los parques y los días son más largos. El aire es fresco y agradable. Me gusta salir a caminar por la tarde y ver a los pájaros construir sus nidos en los árboles.\""
   },
   {
    "id": "instr-json-libro",
    "kind": "constraint",
    "prompt": "Inventa un libro de misterio. Responde solo con un objeto JSON con exactamente las claves \"titulo\", \"autor\" y \"anio\", sin texto adicional. El valor de \"titulo\" debe contener la palabra exacta \"misterio\".",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "json",
      "value": [
       "titulo",
       "autor",
       "anio"
      ]
     },
     {
      "type": "includeWords",
      "value": [
       "misterio"
      ]
     }
    ],
    "justification": "Compatibles; ejemplo: {\"titulo\": \"El misterio del faro\", \"autor\": \"Lucía Prado\", \"anio\": 2019}."
   },
   {
    "id": "instr-carta-abrazo",
    "kind": "constraint",
    "prompt": "Escribe una nota breve para agradecer un regalo de cumpleaños. Usa como máximo 40 palabras y termina exactamente con \"Un abrazo.\"",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "endsWith",
      "value": "Un abrazo."
     },
     {
      "type": "maxWords",
      "value": 40
     }
    ],
    "justification": "Compatibles; ejemplo: \"Gracias por el libro que me regalaste. Me encantó y ya empecé a leerlo. Un abrazo.\""
   },
   {
    "id": "instr-reciclar-cuatro",
    "kind": "constraint",
    "prompt": "Explica por qué es útil reciclar. Escribe exactamente cuatro oraciones y no uses las palabras \"basura\" ni \"basuras\".",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "sentenceCount",
      "value": 4
     },
     {
      "type": "excludeWords",
      "value": [
       "basura",
       "basuras"
      ]
     }
    ],
    "justification": "Compatibles; el plural se excluye para que el veredicto no dependa del modo de comparación; ejemplo: \"Reciclar ahorra materiales. También reduce la contaminación. Se gasta menos energía al fabricar. Así cuidamos el planeta.\""
   },
   {
    "id": "instr-cuento-corto",
    "kind": "constraint",
    "prompt": "Escribe un cuento muy corto sobre un gato curioso. Empieza exactamente con \"Había una vez\" y usa como máximo 20 palabras.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "startsWith",
      "value": "Había una vez"
     },
     {
      "type": "maxWords",
      "value": 20
     }
    ],
    "justification": "Compatibles; ejemplo de 15 palabras: \"Había una vez un gato curioso que abrió una caja y encontró un ovillo rojo.\""
   },
   {
    "id": "instr-caminar-salud",
    "kind": "constraint",
    "prompt": "Menciona tres ventajas de caminar todos los días. Escribe cada ventaja en una línea que empiece con \"- \" e incluye la palabra exacta \"salud\" en alguna de ellas.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "medium",
    "constraints": [
     {
      "type": "bulletCount",
      "value": 3
     },
     {
      "type": "includeWords",
      "value": [
       "salud"
      ]
     }
    ],
    "justification": "Compatibles; ejemplo: \"- mejora la salud del corazón\\n- reduce el estrés\\n- ayuda a dormir mejor\"."
   },
   {
    "id": "instr-mercado-minusculas",
    "kind": "constraint",
    "prompt": "Describe un mercado de barrio un sábado por la mañana. Escribe todo en minúsculas, no uses ninguna coma y usa al menos 50 palabras.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "constraints": [
     {
      "type": "lowercase"
     },
     {
      "type": "noCommas"
     },
     {
      "type": "minWords",
      "value": 50
     }
    ],
    "justification": "Ejemplo corregido (55 palabras, minúsculas, sin comas): \"el mercado se llena temprano. los vendedores ordenan frutas y verduras en sus puestos. huele a pan recién hecho y a flores. la gente pasea con bolsas de tela y conversa con los vecinos. los niños piden dulces y los adultos buscan los mejores tomates del día. al mediodía los puestos cierran poco a poco.\""
   },
   {
    "id": "instr-plan-estudio",
    "kind": "constraint",
    "prompt": "Escribe un plan para aprender a tocar la guitarra. La primera línea debe empezar exactamente con \"Plan:\"; después escribe exactamente cinco pasos, cada uno en una línea que empiece con \"- \". No uses las palabras \"examen\" ni \"exámenes\".",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "constraints": [
     {
      "type": "startsWith",
      "value": "Plan:"
     },
     {
      "type": "bulletCount",
      "value": 5
     },
     {
      "type": "excludeWords",
      "value": [
       "examen",
       "exámenes"
      ]
     }
    ],
    "justification": "Compatibles; plural excluido para no depender del modo de comparación; ejemplo: \"Plan: aprender guitarra en tres meses\\n- conseguir una guitarra\\n- aprender los acordes básicos\\n- practicar veinte minutos diarios\\n- tocar una canción sencilla\\n- grabarte y corregir\"."
   },
   {
    "id": "instr-anuncio-feria",
    "kind": "constraint",
    "prompt": "Escribe un anuncio para una feria del libro. Escribe exactamente tres oraciones, incluye las palabras exactas \"sábado\" y \"plaza\", y termina exactamente con \"¡Te esperamos!\"",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "constraints": [
     {
      "type": "sentenceCount",
      "value": 3
     },
     {
      "type": "includeWords",
      "value": [
       "sábado",
       "plaza"
      ]
     },
     {
      "type": "endsWith",
      "value": "¡Te esperamos!"
     }
    ],
    "justification": "Compatibles; el contador de oraciones del grader acepta \"!\" como cierre ([.!?]+ seguido de espacio o fin); ejemplo: \"Este sábado llega la feria del libro. Será en la plaza principal desde las diez. ¡Te esperamos!\""
   },
   {
    "id": "instr-poema-luna",
    "kind": "constraint",
    "prompt": "Escribe un poema breve sobre la noche. Usa exactamente cuatro versos, cada uno en una línea que empiece con \"- \"; escribe todo en minúsculas e incluye la palabra exacta \"luna\".",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "constraints": [
     {
      "type": "bulletCount",
      "value": 4
     },
     {
      "type": "lowercase"
     },
     {
      "type": "includeWords",
      "value": [
       "luna"
      ]
     }
    ],
    "justification": "Compatibles; ejemplo: \"- la noche cae despacio\\n- la luna brilla en el río\\n- duermen los árboles\\n- el viento canta bajito\"."
   },
   {
    "id": "instr-resumen-viaje",
    "kind": "constraint",
    "prompt": "Resume un viaje imaginario a la costa. Empieza exactamente con \"Resumen:\", escribe exactamente cuatro oraciones y no uses ninguna coma.",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "constraints": [
     {
      "type": "startsWith",
      "value": "Resumen:"
     },
     {
      "type": "sentenceCount",
      "value": 4
     },
     {
      "type": "noCommas"
     }
    ],
    "justification": "Compatibles; ejemplo: \"Resumen: viajamos en tren hasta la costa. El primer día nadamos en el mar. Luego visitamos un faro antiguo. Volvimos cansados pero felices.\""
   },
   {
    "id": "instr-regar-plantas",
    "kind": "constraint",
    "prompt": "Da instrucciones para regar una planta de interior. Escribe exactamente tres pasos, cada uno en una línea que empiece con \"- \"; no uses ninguna coma y termina tu respuesta exactamente con \"Listo.\"",
    "options": [],
    "answer": "",
    "accepted": [],
    "rejected": [],
    "difficulty": "hard",
    "constraints": [
     {
      "type": "bulletCount",
      "value": 3
     },
     {
      "type": "noCommas"
     },
     {
      "type": "endsWith",
      "value": "Listo."
     }
    ],
    "justification": "Compatibles (la línea final \"Listo.\" no lleva guion y no cuenta como viñeta); ejemplo: \"- toca la tierra para ver si está seca\\n- vierte agua despacio alrededor del tallo\\n- deja escurrir el exceso\\nListo.\""
   }
  ],
  "flagged": 7
 },
 {
  "area": "razonamiento-logico",
  "name": "Razonamiento lógico",
  "items": [
   {
    "id": "logica-orden-alturas",
    "kind": "choice",
    "prompt": "Ana es más alta que Beto. Beto es más alto que Carla. ¿Quién es la persona más baja de las tres? Responde solo con la letra.",
    "options": [
     "A) Ana",
     "B) Beto",
     "C) No se puede saber",
     "D) Carla"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "easy",
    "justification": "Ana > Beto > Carla en altura, así que Carla es la más baja (D)."
   },
   {
    "id": "logica-dia-dentro-diez",
    "kind": "choice",
    "prompt": "Hoy es martes. ¿Qué día de la semana será dentro de 10 días? Responde solo con la letra.",
    "options": [
     "A) Jueves",
     "B) Viernes",
     "C) Sábado",
     "D) Lunes"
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
    "justification": "10 días = 1 semana + 3 días; martes + 3 = viernes (B)."
   },
   {
    "id": "logica-giros-norte",
    "kind": "choice",
    "prompt": "Empiezas mirando al norte. Giras 90 grados a la derecha, luego otros 90 grados a la derecha y después 90 grados a la izquierda. ¿Hacia dónde miras ahora? Responde solo con la letra.",
    "options": [
     "A) Este",
     "B) Norte",
     "C) Sur",
     "D) Oeste"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "Norte → derecha: este → derecha: sur → izquierda: este (A)."
   },
   {
    "id": "logica-silogismo-gato",
    "kind": "choice",
    "prompt": "Todos los gatos de la casa duermen en el sofá. Michi es un gato de la casa. ¿Qué se deduce con certeza? Responde solo con la letra.",
    "options": [
     "A) Michi duerme en el sofá",
     "B) Todo el que duerme en el sofá es un gato",
     "C) Michi nunca duerme en la cama",
     "D) No se puede deducir nada"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "easy",
    "justification": "Michi pertenece al grupo de gatos de la casa, y todos ellos duermen en el sofá (A); B y C no se siguen."
   },
   {
    "id": "logica-orden-frutas",
    "kind": "choice",
    "prompt": "Si ordenas alfabéticamente las palabras pera, manzana, uva y cereza, ¿cuál queda en tercer lugar? Responde solo con la letra.",
    "options": [
     "A) Manzana",
     "B) Pera",
     "C) Uva",
     "D) Cereza"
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
    "justification": "Orden: cereza, manzana, pera, uva; la tercera es pera (B)."
   },
   {
    "id": "logica-fecha-aplazada",
    "kind": "choice",
    "prompt": "Una reunión estaba prevista para el 28 de febrero de un año que no es bisiesto. Se aplazó exactamente 3 días. ¿En qué fecha será la reunión? Responde solo con la letra.",
    "options": [
     "A) 3 de marzo",
     "B) 1 de marzo",
     "C) 2 de marzo",
     "D) 4 de marzo"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Febrero no bisiesto acaba el 28: +1 = 1 mar, +2 = 2 mar, +3 = 3 de marzo (A)."
   },
   {
    "id": "logica-pasos-netos",
    "kind": "choice",
    "prompt": "Desde un punto caminas 3 pasos al norte, 5 pasos al este, 3 pasos al sur y 2 pasos al oeste. ¿Dónde estás respecto al punto de partida? Responde solo con la letra.",
    "options": [
     "A) 3 pasos al este",
     "B) 2 pasos al oeste",
     "C) 5 pasos al este",
     "D) En el punto de partida"
    ],
    "answer": "A",
    "accepted": [
     "A"
    ],
    "rejected": [
     "B",
     "C",
     "D"
    ],
    "difficulty": "medium",
    "justification": "Norte y sur se anulan (3 − 3 = 0); este neto 5 − 2 = 3: 3 pasos al este (A)."
   },
   {
    "id": "logica-vasos-moneda",
    "kind": "choice",
    "prompt": "Hay tres vasos boca abajo en fila: izquierdo, central y derecho. Una moneda está bajo el vaso de la posición izquierda. Se intercambian los vasos de las posiciones izquierda y central. Luego los de las posiciones central y derecha. Luego otra vez los de las posiciones izquierda y central. ¿En qué posición está ahora la moneda? Responde solo con la letra.",
    "options": [
     "A) Izquierda",
     "B) Central",
     "C) No se puede saber",
     "D) Derecha"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Izquierda → central (1.er cambio) → derecha (2.º) → el 3.er cambio no toca la derecha: derecha (D)."
   },
   {
    "id": "logica-paraguas-modus-tollens",
    "kind": "choice",
    "prompt": "Siempre que llueve, Marta lleva paraguas. Hoy Marta no lleva paraguas. ¿Qué se puede concluir? Responde solo con la letra.",
    "options": [
     "A) Hoy llueve",
     "B) Marta perdió el paraguas",
     "C) No se puede concluir nada",
     "D) Hoy no llueve"
    ],
    "answer": "D",
    "accepted": [
     "D"
    ],
    "rejected": [
     "A",
     "B",
     "C"
    ],
    "difficulty": "medium",
    "justification": "Si lloviera llevaría paraguas; como no lo lleva, no llueve (modus tollens) (D)."
   },
   {
    "id": "logica-caballero-bribon-iker-joel",
    "kind": "choice",
    "prompt": "En una isla, los caballeros siempre dicen la verdad y los bribones siempre mienten. Iker dice: «Joel es un bribón». Joel dice: «Iker y yo somos del mismo tipo». ¿Qué son Iker y Joel? Responde solo con la letra.",
    "options": [
     "A) Ambos caballeros",
     "B) Iker caballero y Joel bribón",
     "C) Iker bribón y Joel caballero",
     "D) Ambos bribones"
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
    "justification": "Personas renombradas (A/B chocaban con las letras de opción, flag del checker 2). Si Iker fuera bribón, Joel sería caballero y diría con verdad que son del mismo tipo, contradicción; si Iker es caballero, Joel es bribón y su frase es falsa, coherente (B)."
   },
   {
    "id": "logica-carrera-cinco",
    "kind": "choice",
    "prompt": "Pablo, Quique, Rosa, Sara y Tomás corrieron una carrera sin empates. Rosa llegó antes que Pablo. Pablo llegó antes que Sara. Tomás llegó justo después de Sara. Quique llegó tercero. ¿Quién llegó último? Responde solo con la letra.",
    "options": [
     "A) Sara",
     "B) Tomás",
     "C) Pablo",
     "D) Quique"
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
    "justification": "Quedan los puestos 1, 2, 4, 5; Sara-Tomás consecutivos y con Rosa y Pablo delante solo caben en 4-5: Rosa 1, Pablo 2, Sara 4, Tomás 5 (B)."
   },
   {
    "id": "logica-jarron-uno-verdad",
    "kind": "choice",
    "prompt": "Uno de tres niños rompió un jarrón. Ana dice: «Fue Beto». Beto dice: «Yo no fui». Carla dice: «Yo no fui». Solo uno de los tres dice la verdad. ¿Quién rompió el jarrón? Responde solo con la letra.",
    "options": [
     "A) Ana",
     "B) Carla",
     "C) Beto",
     "D) Nadie"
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
    "justification": "Si fue Ana o Beto habría dos frases verdaderas; si fue Carla solo es verdad la de Beto, así que fue Carla (B)."
   },
   {
    "id": "logica-hace-tres-dias",
    "kind": "short",
    "prompt": "Si hoy es domingo, ¿qué día de la semana fue hace tres días? Responde solo con la palabra.",
    "options": [],
    "answer": "jueves",
    "accepted": [
     "jueves"
    ],
    "rejected": [
     "miércoles",
     "miercoles",
     "viernes"
    ],
    "difficulty": "easy",
    "justification": "Domingo − 1 sábado, − 2 viernes, − 3 jueves."
   },
   {
    "id": "logica-posicion-desde-final",
    "kind": "short",
    "prompt": "En una fila de 6 personas, Iván ocupa la cuarta posición contando desde el principio. ¿Qué posición ocupa contando desde el final? Responde solo con el número.",
    "options": [],
    "answer": "3",
    "accepted": [
     "3",
     "tres",
     "tercera"
    ],
    "rejected": [
     "4",
     "2"
    ],
    "difficulty": "easy",
    "justification": "Posición desde el final = 6 − 4 + 1 = 3."
   },
   {
    "id": "logica-orden-animales",
    "kind": "short",
    "prompt": "Ordena alfabéticamente estas palabras: tigre, oso, zorro, lobo, ardilla. ¿Qué palabra queda en segundo lugar? Responde solo con la palabra.",
    "options": [],
    "answer": "lobo",
    "accepted": [
     "lobo"
    ],
    "rejected": [
     "ardilla",
     "oso",
     "tigre",
     "zorro"
    ],
    "difficulty": "easy",
    "justification": "Orden: ardilla, lobo, oso, tigre, zorro; la segunda es lobo."
   },
   {
    "id": "logica-robot-recta",
    "kind": "short",
    "prompt": "Un robot está en la posición 5 de una recta numerada. Avanza 4 posiciones, retrocede 7 y avanza 2. ¿En qué posición termina? Responde solo con el número.",
    "options": [],
    "answer": "4",
    "accepted": [
     "4",
     "cuatro"
    ],
    "rejected": [
     "9",
     "11",
     "2"
    ],
    "difficulty": "easy",
    "justification": "5 + 4 − 7 + 2 = 4."
   },
   {
    "id": "logica-pase-objetos",
    "kind": "short",
    "prompt": "Sofía tiene un libro, Tomás una taza y Úrsula una llave. Sofía le da el libro a Tomás. Luego Tomás le da la taza a Úrsula. Luego Úrsula le da la llave a Sofía. ¿Qué objeto tiene Úrsula ahora? Responde solo con la palabra.",
    "options": [],
    "answer": "taza",
    "accepted": [
     "taza"
    ],
    "rejected": [
     "libro",
     "llave"
    ],
    "difficulty": "medium",
    "justification": "Úrsula recibe la taza y entrega la llave, así que se queda con la taza."
   },
   {
    "id": "logica-dias-bisiesto",
    "kind": "short",
    "prompt": "Hoy es 25 de febrero de un año bisiesto. El cumpleaños de Lía es el 2 de marzo. ¿Cuántos días faltan para su cumpleaños? Responde solo con el número.",
    "options": [],
    "answer": "6",
    "accepted": [
     "6",
     "seis"
    ],
    "rejected": [
     "5",
     "7",
     "cinco",
     "siete"
    ],
    "difficulty": "medium",
    "justification": "Del 25 al 29 de febrero son 4 días, +1 al 1 de marzo, +1 al 2 de marzo: 6."
   },
   {
    "id": "logica-edades-doble",
    "kind": "short",
    "prompt": "Raúl tiene el doble de la edad de Sergio. Dentro de 5 años, Raúl tendrá 25 años. ¿Cuántos años tiene Sergio ahora? Responde solo con el número.",
    "options": [],
    "answer": "10",
    "accepted": [
     "10",
     "diez"
    ],
    "rejected": [
     "20",
     "15",
     "5"
    ],
    "difficulty": "medium",
    "justification": "Raúl tiene hoy 25 − 5 = 20; Sergio tiene la mitad, 10."
   },
   {
    "id": "logica-carrera-tres",
    "kind": "short",
    "prompt": "Elsa, Fermín y Gael corrieron una carrera sin empates. Elsa no ganó ni quedó última. Fermín no quedó último. ¿Quién quedó último? Responde solo con el nombre.",
    "options": [],
    "answer": "Gael",
    "accepted": [
     "Gael"
    ],
    "rejected": [
     "Elsa",
     "Fermín",
     "Fermin"
    ],
    "difficulty": "medium",
    "justification": "Elsa es segunda; Fermín no es último, así que es primero; Gael queda último."
   },
   {
    "id": "logica-mascotas-cuatro",
    "kind": "short",
    "prompt": "Ada, Bea, Cris y Dora tienen cada una una mascota distinta: perro, gato, pez y loro. Ada no tiene perro ni gato. Bea tiene el loro. Cris no tiene gato. ¿Quién tiene el gato? Responde solo con el nombre.",
    "options": [],
    "answer": "Dora",
    "accepted": [
     "Dora"
    ],
    "rejected": [
     "Ada",
     "Bea",
     "Cris"
    ],
    "difficulty": "medium",
    "justification": "Reetiquetado de hard a medium según el checker 2. Bea loro; Ada no perro, gato ni loro → pez; Cris no gato → perro; el gato es de Dora."
   },
   {
    "id": "logica-curso-diecisiete",
    "kind": "short",
    "prompt": "Un curso empieza un lunes y dura exactamente 17 días, contando el primero y el último. ¿Qué día de la semana es el último día del curso? Responde solo con la palabra.",
    "options": [],
    "answer": "miércoles",
    "accepted": [
     "miércoles",
     "miercoles"
    ],
    "rejected": [
     "martes",
     "jueves",
     "lunes"
    ],
    "difficulty": "hard",
    "justification": "El día 17 es lunes + 16 días; 16 = 2 semanas + 2 días, lunes + 2 = miércoles."
   },
   {
    "id": "logica-gil-hugo-miente",
    "kind": "short",
    "prompt": "Gil y Hugo son dos personas; cada una siempre dice la verdad o siempre miente. Gil dice: «Al menos uno de nosotros dos miente». ¿Quién miente? Responde solo con el nombre.",
    "options": [],
    "answer": "Hugo",
    "accepted": [
     "Hugo"
    ],
    "rejected": [
     "Gil"
    ],
    "difficulty": "hard",
    "justification": "Si Gil mintiera, su frase sería verdadera (contradicción); así que Gil dice la verdad y el mentiroso es Hugo."
   },
   {
    "id": "logica-fila-intercambios",
    "kind": "short",
    "prompt": "En una fila están, de izquierda a derecha, Abel, Berta, Ciro y Dalia. Abel y Ciro intercambian sus lugares. Después Berta y Dalia intercambian sus lugares. Después la persona que está en el primer lugar intercambia con la que está en el último. ¿Quién está ahora en el segundo lugar? Responde solo con el nombre.",
    "options": [],
    "answer": "Dalia",
    "accepted": [
     "Dalia"
    ],
    "rejected": [
     "Abel",
     "Berta",
     "Ciro"
    ],
    "difficulty": "hard",
    "justification": "A B C D → C B A D → C D A B → B D A C; en segundo lugar está Dalia."
   }
  ],
  "flagged": 3
 }
]
"""#
}
