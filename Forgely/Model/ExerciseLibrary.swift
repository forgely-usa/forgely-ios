import Foundation

/// Built-in lifts for the program builder. Names stay unique so a saved program can keep using them.
enum ExerciseLibrary {
    static let muscles = ["Chest", "Back", "Shoulders", "Biceps", "Triceps", "Quads", "Hamstrings", "Glutes", "Calves", "Core", "Full body"]

    static let extra: [LibraryExercise] = [
        lift("Incline barbell press", "Chest", "Barbell", 4, "6–8", 150, "Lower the bar to the upper chest. Elbows stay under the bar."),
        lift("Decline barbell press", "Chest", "Barbell", 3, "6–8", 120, "Feet locked in. Touch the lower chest and press."),
        lift("Incline dumbbell press", "Chest", "Dumbbell", 3, "8–10", 90, "Stop a hand short of locking the elbows."),
        lift("Decline dumbbell press", "Chest", "Dumbbell", 3, "8–10", 90, "Control the bells to the lower chest."),
        lift("Dumbbell fly", "Chest", "Dumbbell", 3, "10–12", 60, "Soft elbows. Stop when the chest is stretched."),
        lift("Cable fly", "Chest", "Cable", 3, "12–15", 60, "Squeeze the handles together in front of the chest."),
        lift("Low cable fly", "Chest", "Cable", 3, "12–15", 60, "Sweep the handles up and in."),
        lift("Pec deck", "Chest", "Machine", 3, "10–12", 60, "Keep a soft bend in the elbows and pause at the front."),
        lift("Machine chest press", "Chest", "Machine", 3, "8–10", 90, "Press until the arms are almost straight."),
        lift("Smith machine bench press", "Chest", "Smith Machine", 3, "6–8", 120, "Touch the chest and press on the fixed path."),
        lift("Push-up", "Chest", "Bodyweight", 3, "8–15", 60, "Body in one line. Chest to the floor."),
        lift("Dip", "Chest", "Bodyweight", 3, "6–10", 90, "Lean slightly forward. Stop before the shoulders shrug."),
        lift("Band chest press", "Chest", "Bands", 3, "12–15", 60, "Press the band forward without shrugging."),

        lift("Pull-up", "Back", "Bodyweight", 3, "5–8", 120, "Full hang, then pull until the chin clears the bar."),
        lift("Chin-up", "Back", "Bodyweight", 3, "5–8", 120, "Palms toward you. Pull the chest to the bar."),
        lift("Assisted pull-up", "Back", "Machine", 3, "8", 90, "Use only enough help to finish clean reps."),
        lift("Wide-grip lat pulldown", "Back", "Cable", 3, "8–10", 90, "Pull the bar to the upper chest."),
        lift("Close-grip pulldown", "Back", "Cable", 3, "10–12", 90, "Elbows drive down toward the ribs."),
        lift("Seated cable row", "Back", "Cable", 3, "10", 90, "Sit tall. Pull the handle to the ribs."),
        lift("T-bar row", "Back", "Barbell", 3, "8–10", 120, "Hinge and pull the handles to the stomach."),
        lift("Chest-supported row", "Back", "Dumbbell", 3, "8–10", 90, "Chest stays on the pad. Squeeze the shoulder blades."),
        lift("Pendlay row", "Back", "Barbell", 4, "5", 150, "Bar starts on the floor each rep. Torso stays still."),
        lift("One-arm dumbbell row", "Back", "Dumbbell", 3, "8–10", 75, "Pull the bell to the hip. No torso twist."),
        lift("Inverted row", "Back", "Bodyweight", 3, "8–12", 75, "Body straight. Pull the chest to the bar."),
        lift("Straight-arm pulldown", "Back", "Cable", 3, "12", 60, "Arms nearly straight. Push the bar to the thighs."),
        lift("Rack pull", "Back", "Barbell", 3, "5", 180, "Start above the knee. Stand tall without leaning back."),
        lift("Meadows row", "Back", "Barbell", 3, "8–10", 90, "Hinge and row the bar toward the hip."),
        lift("Band row", "Back", "Bands", 3, "12–15", 60, "Pull the band to the ribs and control the return."),

        lift("Arnold press", "Shoulders", "Dumbbell", 3, "8–10", 90, "Rotate the palms as you press overhead."),
        lift("Dumbbell shoulder press", "Shoulders", "Dumbbell", 3, "8–10", 90, "Press the bells overhead without flaring the ribs."),
        lift("Machine shoulder press", "Shoulders", "Machine", 3, "8–10", 90, "Press until the arms are almost straight."),
        lift("Smith machine overhead press", "Shoulders", "Smith Machine", 3, "6–8", 120, "Press on the fixed path. Ribs stay down."),
        lift("Lateral raise", "Shoulders", "Dumbbell", 3, "12–15", 60, "Lead with the elbows and stop at shoulder height."),
        lift("Cable lateral raise", "Shoulders", "Cable", 3, "12–15", 60, "Raise the handle out to the side, not forward."),
        lift("Front raise", "Shoulders", "Dumbbell", 3, "10–12", 60, "Raise to eye level. Do not swing."),
        lift("Rear delt fly", "Shoulders", "Dumbbell", 3, "12–15", 60, "Hinge and raise the bells out to the sides."),
        lift("Face pull", "Shoulders", "Cable", 3, "12–15", 60, "Pull toward the face and finish with the hands by the ears."),
        lift("Upright row", "Shoulders", "EZ-Bar", 3, "8–10", 90, "Pull to the lower chest. Stop if the shoulders pinch."),
        lift("Band pull-apart", "Shoulders", "Bands", 3, "15", 45, "Pull the band apart until the arms are wide."),
        lift("Landmine press", "Shoulders", "Barbell", 3, "8", 90, "Press the bar up and forward. Brace the trunk."),

        lift("Barbell curl", "Biceps", "Barbell", 3, "8", 60, "Elbows stay still. Lower all the way."),
        lift("EZ-bar curl", "Biceps", "EZ-Bar", 3, "8–10", 60, "Wrists stay neutral on the angled bar."),
        lift("Dumbbell curl", "Biceps", "Dumbbell", 3, "8–10", 60, "Turn the palm up as the bell rises."),
        lift("Hammer curl", "Biceps", "Dumbbell", 3, "10", 60, "Thumbs up. Elbows stay beside the ribs."),
        lift("Incline dumbbell curl", "Biceps", "Dumbbell", 3, "10", 60, "Arms hang straight down before each curl."),
        lift("Preacher curl", "Biceps", "EZ-Bar", 3, "8–10", 60, "Upper arms stay on the pad."),
        lift("Cable curl", "Biceps", "Cable", 3, "10–12", 60, "Elbows pinned. Curl the bar without swinging."),
        lift("Concentration curl", "Biceps", "Dumbbell", 3, "10", 60, "Brace the elbow on the thigh and curl slowly."),
        lift("Band curl", "Biceps", "Bands", 3, "12–15", 45, "Stand on the band and curl without leaning back."),

        lift("Close-grip bench press", "Triceps", "Barbell", 3, "6–8", 120, "Hands just inside shoulder width. Elbows stay in."),
        lift("Skull crusher", "Triceps", "EZ-Bar", 3, "8–10", 75, "Lower the bar toward the forehead. Elbows stay pointed up."),
        lift("Rope pushdown", "Triceps", "Cable", 3, "10–12", 60, "Split the rope at the bottom. Elbows stay pinned."),
        lift("Cable pushdown", "Triceps", "Cable", 3, "10–12", 60, "Straighten the arms and come back slowly."),
        lift("Overhead cable extension", "Triceps", "Cable", 3, "10–12", 60, "Upper arms stay beside the ears."),
        lift("Overhead dumbbell extension", "Triceps", "Dumbbell", 3, "10", 60, "Lower the bell behind the head and press up."),
        lift("Dumbbell kickback", "Triceps", "Dumbbell", 3, "12", 60, "Upper arm still. Straighten the elbow."),
        lift("Bench dip", "Triceps", "Bodyweight", 3, "8–12", 60, "Shoulders stay down. Stop before they roll forward."),
        lift("JM press", "Triceps", "Barbell", 3, "8", 90, "Lower toward the neck, then press."),
        lift("Band pushdown", "Triceps", "Bands", 3, "12–15", 45, "Pin the elbows and straighten the arms."),

        lift("Front squat", "Quads", "Barbell", 4, "5", 180, "Elbows high. Sit straight down between the hips."),
        lift("Hack squat", "Quads", "Machine", 3, "8–10", 120, "Back stays on the pad. Knees track over the toes."),
        lift("Leg press", "Quads", "Machine", 3, "10", 120, "Feet flat. Stop short of locking the knees."),
        lift("Smith machine squat", "Quads", "Smith Machine", 3, "6–8", 120, "Feet slightly forward. Sit between the hips."),
        lift("Bulgarian split squat", "Quads", "Dumbbell", 3, "8", 90, "Rear foot on the bench. Front heel stays heavy."),
        lift("Leg extension", "Quads", "Machine", 3, "10–12", 60, "Squeeze at the top and lower under control."),
        lift("Step-up", "Quads", "Dumbbell", 3, "8", 75, "Drive through the whole front foot."),
        lift("Sissy squat", "Quads", "Bodyweight", 3, "8–10", 60, "Knees travel forward. Keep the hips extended."),
        lift("Goblet reverse lunge", "Quads", "Kettlebell", 3, "8", 75, "Step back and keep the front heel down."),
        lift("Band squat", "Quads", "Bands", 3, "12–15", 60, "Stand on the band and squat without the knees caving."),

        lift("Conventional deadlift", "Hamstrings", "Barbell", 3, "5", 180, "Brace before the bar leaves the floor."),
        lift("Sumo deadlift", "Hamstrings", "Barbell", 3, "5", 180, "Wide stance. Push the floor apart and stand."),
        lift("Stiff-leg deadlift", "Hamstrings", "Barbell", 3, "8", 120, "Soft knees. Hinge until the hamstrings catch."),
        lift("Lying leg curl", "Hamstrings", "Machine", 3, "10", 75, "Curl the pad all the way in."),
        lift("Seated leg curl", "Hamstrings", "Machine", 3, "10", 75, "Hips stay down. Curl and pause."),
        lift("Nordic curl", "Hamstrings", "Bodyweight", 3, "5–6", 90, "Lower slowly. Catch yourself if needed."),
        lift("Good morning", "Hamstrings", "Barbell", 3, "8", 90, "Hinge with a flat back. Stop when the hamstrings load."),
        lift("Single-leg Romanian deadlift", "Hamstrings", "Dumbbell", 3, "8", 75, "Hips stay square as the free leg reaches back."),
        lift("Kettlebell swing", "Hamstrings", "Kettlebell", 4, "12", 60, "Hinge and snap the hips. The bell floats to chest height."),
        lift("Glute-ham raise", "Hamstrings", "Machine", 3, "6–8", 90, "Lower under control and curl back up."),

        lift("Barbell hip thrust", "Glutes", "Barbell", 3, "8", 120, "Pause at the top with the ribs down."),
        lift("Glute bridge", "Glutes", "Bodyweight", 3, "10–12", 60, "Drive through the heels and squeeze at the top."),
        lift("Cable kickback", "Glutes", "Cable", 3, "12", 60, "Keep the hips square and kick straight back."),
        lift("Hip abduction", "Glutes", "Machine", 3, "12–15", 60, "Press the pads out and pause."),
        lift("Hip adduction", "Glutes", "Machine", 3, "12–15", 60, "Squeeze the pads together and pause."),
        lift("Frog pump", "Glutes", "Bodyweight", 3, "15", 45, "Soles together. Drive the hips up."),
        lift("Curtsy lunge", "Glutes", "Dumbbell", 3, "8", 75, "Step back and across. Front knee tracks the toes."),
        lift("Band lateral walk", "Glutes", "Bands", 3, "12", 45, "Stay low and step sideways without the knees caving."),

        lift("Standing calf raise", "Calves", "Machine", 3, "10–12", 60, "Pause at the top and let the heels drop."),
        lift("Seated calf raise", "Calves", "Machine", 3, "12", 60, "Full stretch at the bottom, pause at the top."),
        lift("Smith machine calf raise", "Calves", "Smith Machine", 3, "10", 60, "Heels drop below the step, then rise."),
        lift("Single-leg calf raise", "Calves", "Bodyweight", 3, "10", 45, "Hold a wall for balance and use the full range."),
        lift("Donkey calf raise", "Calves", "Machine", 3, "10–12", 60, "Hinge slightly and drive through the balls of the feet."),
        lift("Leg press calf raise", "Calves", "Machine", 3, "12", 60, "Press through the toes. Do not bounce."),

        lift("Hanging leg raise", "Core", "Bodyweight", 3, "8–10", 60, "Lift the legs without swinging."),
        lift("Hanging knee raise", "Core", "Bodyweight", 3, "10", 60, "Curl the knees toward the chest."),
        lift("Cable crunch", "Core", "Cable", 3, "12", 60, "Curl the ribs toward the hips."),
        lift("Ab wheel", "Core", "Bodyweight", 3, "8", 60, "Roll out only as far as the low back stays quiet."),
        lift("Dead bug", "Core", "Bodyweight", 3, "8", 45, "Low back stays on the floor as the limbs reach."),
        lift("Side plank", "Core", "Bodyweight", 3, "30 sec", 45, "Hips high. Body in one line."),
        lift("Pallof press", "Core", "Cable", 3, "10", 60, "Press straight out and do not let the cable twist you."),
        lift("Russian twist", "Core", "Bodyweight", 3, "12", 45, "Rotate the ribs, not just the arms."),
        lift("Cable woodchop", "Core", "Cable", 3, "10", 60, "Turn through the trunk and keep the arms long."),
        lift("Decline sit-up", "Core", "Bodyweight", 3, "10", 60, "Curl up one vertebra at a time."),
        lift("Weighted crunch", "Core", "Dumbbell", 3, "12", 60, "Hold the bell at the chest and curl the ribs in."),
        lift("Bird dog", "Core", "Bodyweight", 3, "8", 45, "Reach opposite arm and leg without rocking."),

        lift("Power clean", "Full body", "Barbell", 4, "3", 180, "Extend the hips, then catch the bar on the shoulders."),
        lift("Hang clean", "Full body", "Barbell", 4, "3", 150, "Start above the knee. Catch tall."),
        lift("Push press", "Full body", "Barbell", 3, "5", 120, "Dip and drive the bar overhead."),
        lift("Thruster", "Full body", "Barbell", 3, "8", 90, "Squat, then drive the bar overhead in one motion."),
        lift("Farmer carry", "Full body", "Dumbbell", 3, "40 yd", 90, "Stand tall and walk without leaning."),
        lift("Suitcase carry", "Full body", "Dumbbell", 3, "40 yd", 75, "Hold one bell and do not lean toward it."),
        lift("Sled push", "Full body", "Machine", 4, "20 yd", 90, "Stay low and drive through the whole foot."),
        lift("Battle ropes", "Full body", "Other", 4, "30 sec", 60, "Make waves without shrugging."),
        lift("Burpee", "Full body", "Bodyweight", 3, "8", 60, "Chest to the floor, then stand and jump."),
        lift("Box jump", "Full body", "Bodyweight", 3, "5", 90, "Land soft with the whole foot on the box."),
        lift("Kettlebell clean", "Full body", "Kettlebell", 3, "6", 75, "Hike the bell, then catch it at the shoulder."),
        lift("Turkish get-up", "Full body", "Kettlebell", 2, "3", 90, "Keep the eyes on the bell the whole way up."),
        lift("Wall ball", "Full body", "Other", 3, "12", 60, "Squat, then throw the ball to the target."),
        lift("Row erg", "Full body", "Machine", 1, "500 m", 90, "Drive with the legs, then the hips, then the arms."),
        lift("Assault bike", "Full body", "Machine", 1, "8 min", 60, "Keep a steady pace you can hold."),
    ]

    static func all(base: [LibraryExercise] = SampleData.shared.exerciseLibrary) -> [LibraryExercise] {
        var seen = Set<String>()
        var result: [LibraryExercise] = []
        for item in base + extra {
            let key = item.name.lowercased()
            if seen.insert(key).inserted { result.append(tagged(item)) }
        }
        return result
    }

    static func matching(_ items: [LibraryExercise], query: String, muscle: String?) -> [LibraryExercise] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let muscle, item.muscle != muscle { return false }
            if needle.isEmpty { return true }
            let haystack = [item.name, item.muscle ?? "", item.equipment ?? "", item.cue].joined(separator: " ").lowercased()
            return haystack.contains(needle)
        }
    }

    static func custom(name: String) -> LibraryExercise? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return LibraryExercise(name: trimmed, cue: "Move with control and stop the set while the reps are clean.", sets: 3, reps: "8", restSec: 90, note: nil, muscle: "Full body", equipment: "Other")
    }

    /// The original sample list has no muscle tag. Fill one in so those staples still show under a filter.
    private static func tagged(_ item: LibraryExercise) -> LibraryExercise {
        guard item.muscle == nil else { return item }
        var next = item
        switch item.name {
        case "Back squat", "Goblet squat": next.muscle = "Quads"; next.equipment = item.name == "Goblet squat" ? "Dumbbell" : "Barbell"
        case "Bench press", "Dumbbell bench press": next.muscle = "Chest"; next.equipment = item.name == "Bench press" ? "Barbell" : "Dumbbell"
        case "Deadlift", "Romanian deadlift": next.muscle = "Hamstrings"; next.equipment = "Barbell"
        case "Overhead press": next.muscle = "Shoulders"; next.equipment = "Barbell"
        case "Barbell row", "Lat pulldown": next.muscle = "Back"; next.equipment = item.name == "Lat pulldown" ? "Cable" : "Barbell"
        case "Hip thrust": next.muscle = "Glutes"; next.equipment = "Barbell"
        case "Walking lunge": next.muscle = "Quads"; next.equipment = "Dumbbell"
        case "Plank": next.muscle = "Core"; next.equipment = "Bodyweight"
        default: next.muscle = "Full body"
        }
        return next
    }

    private static func lift(_ name: String, _ muscle: String, _ equipment: String, _ sets: Int, _ reps: String, _ rest: Int, _ cue: String) -> LibraryExercise {
        LibraryExercise(name: name, cue: cue, sets: sets, reps: reps, restSec: rest, note: nil, muscle: muscle, equipment: equipment)
    }
}
