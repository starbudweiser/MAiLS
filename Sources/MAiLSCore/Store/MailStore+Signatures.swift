import Foundation
import GRDB

extension MailStore {
    public func signatures() async throws -> [MailSignature] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT id, name, is_default, content FROM signatures ORDER BY id").compactMap { row in
                let json: String = row["content"]
                guard let content = try? JSONDecoder().decode(MailSignature.Content.self, from: Data(json.utf8)) else { return nil }
                return MailSignature(id: row["id"], name: row["name"], isDefault: row["is_default"], content: content)
            }
        }
    }

    /// Enregistre (`id == 0` : nouvelle) et renvoie l'identifiant. La première signature devient celle par défaut.
    @discardableResult
    public func save(_ signature: MailSignature) async throws -> Int64 {
        let json = String(decoding: try JSONEncoder().encode(signature.content), as: UTF8.self)
        return try await pool.write { db in
            if signature.id == 0 {
                let first = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM signatures") == 0
                try db.execute(sql: "INSERT INTO signatures(name, is_default, content) VALUES (?, ?, ?)",
                               arguments: [signature.name, first, json])
                return db.lastInsertedRowID
            }
            try db.execute(sql: "UPDATE signatures SET name = ?, content = ? WHERE id = ?", arguments: [signature.name, json, signature.id])
            return signature.id
        }
    }

    public func setDefaultSignature(_ id: Int64) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE signatures SET is_default = (id = ?)", arguments: [id])
        }
    }

    public func deleteSignature(_ id: Int64) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM signatures WHERE id = ?", arguments: [id])
            if try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM signatures WHERE is_default") == 0 {
                try db.execute(sql: "UPDATE signatures SET is_default = 1 WHERE id = (SELECT MIN(id) FROM signatures)")
            }
        }
    }

    public func learnedRecipes() async throws -> [LearnedRecipe] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT id, name, source, recipe FROM signature_recipes ORDER BY id").compactMap { row in
                let json: String = row["recipe"]
                guard let recipe = try? JSONDecoder().decode(StyleRecipe.self, from: Data(json.utf8)) else { return nil }
                return LearnedRecipe(id: row["id"], name: row["name"], source: row["source"], recipe: recipe)
            }
        }
    }

    public func add(_ learned: LearnedRecipe) async throws {
        let json = String(decoding: try JSONEncoder().encode(learned.recipe), as: UTF8.self)
        try await pool.write { db in
            try db.execute(sql: "INSERT INTO signature_recipes(name, source, recipe) VALUES (?, ?, ?)",
                           arguments: [learned.name, learned.source, json])
        }
    }

    public func deleteRecipe(_ id: Int64) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM signature_recipes WHERE id = ?", arguments: [id])
        }
    }
}
