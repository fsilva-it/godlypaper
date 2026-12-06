import Foundation
import GPCore
import Testing

@Suite struct WEProjectTests {
    @Test func parsesRealWorldWebProject() throws {
        // Field shapes seen in actual Workshop project.json files.
        let json = """
        {
          "contentrating": "Everyone",
          "description": "A test wallpaper",
          "file": "index.html",
          "general": {
            "properties": {
              "schemecolor": {
                "order": 0, "text": "ui_browse_properties_scheme_color",
                "type": "color", "value": "0.2 0.5 0.9"
              },
              "speed": {
                "order": 1, "text": "Speed", "type": "slider",
                "value": 1.5, "min": 0, "max": 5, "step": 0.1
              },
              "showclock": { "order": 2, "text": "Show clock", "type": "checkbox", "value": true },
              "quality": {
                "order": 3, "text": "Quality", "type": "combo", "value": "high",
                "options": [
                  { "label": "Low", "value": "low" },
                  { "label": "High", "value": "high" }
                ]
              }
            }
          },
          "preview": "preview.gif",
          "tags": ["Abstract"],
          "title": "Test Wallpaper",
          "type": "web",
          "workshopid": "123456789"
        }
        """
        let project = try WEProject.parse(data: Data(json.utf8))
        #expect(project.title == "Test Wallpaper")
        #expect(project.type == "web")
        #expect(project.file == "index.html")
        let props = try #require(project.general?.properties)
        #expect(props["schemecolor"]?.type == "color")
        #expect(props["schemecolor"]?.value == .string("0.2 0.5 0.9"))
        #expect(props["speed"]?.value == .number(1.5))
        #expect(props["speed"]?.max == 5)
        #expect(props["showclock"]?.value == .bool(true))
        #expect(props["quality"]?.options?.count == 2)
        #expect(props["quality"]?.options?[1].value == .string("high"))
        #expect(project.workshopid == .string("123456789"))
    }

    @Test func numbersEncodedAsStringsSurviveAsStrings() throws {
        let json = """
        {"general":{"properties":{"amount":{"type":"slider","value":"42"}}}}
        """
        let project = try WEProject.parse(data: Data(json.utf8))
        #expect(project.general?.properties?["amount"]?.value == .string("42"))
    }

    @Test func missingGeneralSectionIsFine() throws {
        let project = try WEProject.parse(data: Data(#"{"title":"x","type":"video","file":"a.mp4"}"#.utf8))
        #expect(project.defaultPropertyValues.isEmpty)
        #expect(project.type == "video")
    }

    @Test func defaultPropertyValuesCollectsValues() throws {
        let json = """
        {"general":{"properties":{
          "a":{"type":"checkbox","value":false},
          "b":{"type":"slider","value":2},
          "c":{"type":"textinput"}
        }}}
        """
        let project = try WEProject.parse(data: Data(json.utf8))
        let defaults = project.defaultPropertyValues
        #expect(defaults["a"] == .bool(false))
        #expect(defaults["b"] == .number(2))
        #expect(defaults["c"] == nil)
    }

    @Test func propertyValueRoundTripsThroughCodable() throws {
        let values: [String: WEPropertyValue] = [
            "b": .bool(true), "n": .number(3.25), "s": .string("0.1 0.2 0.3"),
        ]
        let data = try JSONEncoder().encode(values)
        let decoded = try JSONDecoder().decode([String: WEPropertyValue].self, from: data)
        #expect(decoded == values)
    }

    @Test func garbageThrows() {
        #expect(throws: Error.self) {
            _ = try WEProject.parse(data: Data("not json".utf8))
        }
    }
}
