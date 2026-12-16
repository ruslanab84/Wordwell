import SwiftData

/// Saves `context`, or replaces it with a fresh one if that fails. A failed change stays pending, inserts even
/// past `rollback()`, so later reads would show it and the next save would write it together with the retry.
func saveOrReset(_ context: inout ModelContext) throws {
    do {
        try context.save()
    } catch {
        context = ModelContext(context.container)
        throw error
    }
}
