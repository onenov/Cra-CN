import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let files = CommandLine.arguments
guard files.count >= 3, let questions = try? String(contentsOfFile: files[1], encoding: .utf8),
      let answersFile = fopen(files[2], "w") else {
    FileHandle.standardError.write(Data("usage: answers <questions> <answers>\n".utf8))
    exit(64)
}
MainActor.assumeIsolated {
    let table = answers()
    var last = ""
    for line in questions.split(separator: "\n") {
        autoreleasepool {
            var reply: J
            do {
                let q = try J(parsing: Data(line.utf8))
                let id = try rString(q["id"])
                if id != last { seenReset(); last = id }
                if let f = table[id] {
                    seenStart()
                    let out = try f(q["in"])
                    reply = .obj(["out": out])
                    if let new = seenNew() { reply = .obj(["out": out, "new": .int(new), "way": .int(seenWay())]) }
                } else { reply = .obj(["gone": .bool(true)]) }
            } catch let bad as Bad { reply = .obj(["bad": .str(bad.why)]) } catch { reply = .obj(["bad": .str("\(error)")]) }
            // Written at once: when a question brings the program down, what came before it is answered.
            fputs(reply.text + "\n", answersFile)
            fflush(answersFile)
        }
    }
}
fclose(answersFile)
