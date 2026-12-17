import SwiftUI

struct RecipeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var recipeId: String
    var body: some View {
        Screen {
            if let recipe = Catalog.recipe(recipeId) {
                let servings = store.state.servings[recipe.id] ?? recipe.servings
                let multiplier = Double(servings) / Double(max(1, recipe.servings))
                HStack(alignment: .center, spacing: 14) {
                    PlateView(colors: recipe.plate, size: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Headline(recipe.name, size: 26)
                        if let line = nutritionLine(recipe), !line.isEmpty {
                            Text(line).font(.system(size: 14)).foregroundStyle(theme.muted)
                        }
                    }
                }
                Lede(recipe.blurb)
                HStack {
                    Text("Servings").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                    Spacer()
                    Button { store.setServings(recipe.id, servings - 1) } label: { Image(systemName: "minus") }.buttonStyle(.ghostSmall).disabled(servings <= 1)
                    Text("\(servings)").font(Fonts.display(22)).foregroundStyle(theme.ink).frame(minWidth: 34)
                    Button { store.setServings(recipe.id, servings + 1) } label: { Image(systemName: "plus") }.buttonStyle(.ghostSmall).disabled(servings >= 8)
                }
                .card(padding: 14)
                if !recipe.ingredients.isEmpty {
                SectionHead("Ingredients")
                VStack(spacing: 0) {
                    ForEach(recipe.ingredients, id: \.id) { item in
                        HStack {
                            Text(item.name).foregroundStyle(theme.ink)
                            Spacer()
                            Text(Logic.formatQty(item.amount * multiplier, item.unit)).foregroundStyle(theme.muted)
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                    }
                }
                .card(padding: 14)
                }
                if !recipe.steps.isEmpty {
                SectionHead("Steps")
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.btnInk).frame(width: 28, height: 28).background(Circle().fill(theme.accent))
                        Text(step).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                }
                if !recipe.allergens.isEmpty { Fine("Contains: \(recipe.allergens.joined(separator: ", ")).") }
            } else {
                EmptyStateView(title: "Recipe not found", message: "It may have been removed.")
            }
        }
        .navigationTitle("Recipe")
        .navigationBarTitleDisplayMode(.inline)
    }
}

func nutritionLine(_ recipe: Recipe) -> String? {
    var bits: [String] = []
    if recipe.minutes > 0 { bits.append("\(recipe.minutes) min") }
    if recipe.calories > 0 { bits.append("\(recipe.calories) cal") }
    if recipe.protein > 0 { bits.append("\(recipe.protein)g protein") }
    if let carbs = recipe.carbs { bits.append("\(carbs)g carbs") }
    if let fat = recipe.fat { bits.append("\(fat)g fat") }
    return bits.isEmpty ? nil : bits.joined(separator: " · ")
}

struct ShoppingListLink: View {
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        Button { router.push(.shopping) } label: {
            HStack(spacing: 12) {
                Image(systemName: "bag.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.btnInk)
                    .frame(width: 40, height: 40).background(Circle().fill(theme.accent))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shopping list").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                    Text("This week’s meals, grouped by aisle").font(.system(size: 13)).foregroundStyle(theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(theme.faint)
            }
            .card(padding: 14)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shoppingList")
    }
}

struct GroceryView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @State private var newItem = ""

    var body: some View {
        let state = store.state
        Screen {
            Kicker("This week")
            Headline("Shopping list")
            if let program = Logic.getProgram(state, state.activeProgramId) {
                if !Logic.hasMeals(program) {
                    Fine("This program doesn’t include meals.")
                } else {
                let weekKey = Logic.weekKey(program.id, state.week)
                let lines = Logic.buildGrocery(program, state, currentWeekKey: weekKey)
                let checked = lines.filter { state.groceryChecked[$0.key] == true }.count
                Text("\(program.title) · week \(state.week) · \(checked) of \(lines.count) in the cart").font(.system(size: 15)).foregroundStyle(theme.muted)
                HStack(spacing: 10) {
                    LabeledField(label: "", placeholder: "Add an item", text: $newItem)
                    Button("Add") {
                        store.addGrocery(newItem, weekKey: weekKey)
                        newItem = ""
                    }
                    .buttonStyle(.primarySmall)
                    .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(AISLES, id: \.self) { aisle in
                    let items = lines.filter { $0.aisle == aisle }
                    if !items.isEmpty {
                        Kicker(aisle).padding(.top, 6)
                        VStack(spacing: 0) {
                            ForEach(items) { line in
                                let on = state.groceryChecked[line.key] == true
                                HStack(spacing: 12) {
                                    Button { store.toggleGrocery(line.key) } label: {
                                        Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 22)).foregroundStyle(on ? theme.accent : theme.faint)
                                    }
                                    .buttonStyle(.plain)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(line.name).foregroundStyle(theme.ink).strikethrough(on)
                                        if !line.added { Text(Logic.formatQty(line.amount, line.unit)).font(.system(size: 13)).foregroundStyle(theme.muted) }
                                    }
                                    Spacer()
                                    Button { store.removeGrocery(line.key) } label: { Image(systemName: "xmark").foregroundStyle(theme.faint) }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Remove \(line.name)")
                                }
                                .padding(.vertical, 10)
                                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                            }
                        }
                        .card(padding: 14)
                    }
                }
                if lines.isEmpty { Fine("No ingredients on this week’s meals yet. You can still add your own.") }
                else { Fine("Built from every meal this week, scaled to your servings. Like ingredients are combined.") }
                }
            } else {
                EmptyStateView(title: "No list yet", message: "Start a program and the week’s meals turn into a list.", actionTitle: "Browse programs") { router.go(.discover) }
                    .card()
            }
        }
        .navigationTitle("Shopping list")
        .navigationBarTitleDisplayMode(.inline)
    }
}
