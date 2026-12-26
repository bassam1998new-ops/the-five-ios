import importlib.util
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("compose", Path(__file__).with_name("compose-openapi.py"))
compose = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compose)


def body(schema):
    return {"description": "", "content": {"application/json": {"schema": schema}}}


def inputs():
    live = {
        "openapi": "3.1.0", "info": {"title": "API", "version": "1"},
        "components": {"schemas": {"ErrorEnvelope": {"type": "object", "properties": {
            "error": {"type": "object", "properties": {"code": {"type": "string", "enum": ["conflict"]}}},
        }}}},
        "paths": {
            "/v1/leave/{id}": {"post": {
                "parameters": [{"name": "X-App-Version", "in": "header"}, {"name": "id", "in": "path"}],
                "responses": {"200": body({"type": "object", "additionalProperties": False})},
            }},
            "/v1/tasks": {"get": {"x-not-available": True, "responses": {"501": body({"type": "object"})}}},
        },
    }
    previous = {
        "components": {"schemas": {
            "TaskList": {"type": "object", "properties": {"kind": {"$ref": "#/components/schemas/Kind"}}},
            "Kind": {"type": "string", "const": "task"}, "Unused": {"type": "string"},
            "PushDataPayload": {"type": "object"},
        }},
        "paths": {"/v1/tasks": {"get": {
            "operationId": "listTasks",
            "responses": {"200": body({"$ref": "#/components/schemas/TaskList"})},
        }}},
    }
    return live, previous


class ComposeTests(unittest.TestCase):
    def setUp(self):
        self.document = compose.Composer(*inputs()).compose()

    def test_live_operation_keeps_its_own_shape_and_gets_a_name(self):
        operation = self.document["paths"]["/v1/leave/{id}"]["post"]
        self.assertTrue(operation["x-live"])
        self.assertEqual(operation["operationId"], "postLeaveId")
        self.assertEqual([item["name"] for item in operation["parameters"]], ["id"])
        self.assertEqual(self.document["components"]["schemas"]["PostLeaveIdResponse"], {"type": "object"})

    def test_unavailable_operation_is_typed_and_still_says_501(self):
        operation = self.document["paths"]["/v1/tasks"]["get"]
        self.assertFalse(operation["x-live"])
        self.assertEqual(set(operation["responses"]), {"200", "501"})
        self.assertEqual(self.document["components"]["schemas"]["Kind"]["enum"], ["task"])

    def test_only_used_schemas_are_kept(self):
        schemas = self.document["components"]["schemas"]
        self.assertNotIn("Unused", schemas)
        self.assertIn("PushDataPayload", schemas)

    def test_new_server_error_codes_stay_readable(self):
        code = self.document["components"]["schemas"]["ErrorEnvelope"]["properties"]["error"]["properties"]["code"]
        self.assertNotIn("enum", code)

    def test_missing_typed_shape_stops_the_build(self):
        live, previous = inputs()
        previous["paths"] = {}
        with self.assertRaises(SystemExit):
            compose.Composer(live, previous).compose()

    def test_names_the_app_already_uses_are_kept(self):
        live, previous = inputs()
        previous["paths"]["/v1/leave/{id}"] = {"post": {"operationId": "answerLeave", "responses": {}}}
        document = compose.Composer(live, previous).compose()
        self.assertEqual(document["paths"]["/v1/leave/{id}"]["post"]["operationId"], "answerLeave")

    def test_session_navigation_retains_strict_variants_but_other_shapes_stay_additive(self):
        live, previous = inputs()
        variants = [
            {"type": "object", "properties": {"kind": {"type": "string", "const": kind}},
             "required": ["kind"], "additionalProperties": False}
            for kind in ("linked", "limited", "none")
        ]
        projection = {
            "type": "object", "properties": {"employee_space": {"oneOf": variants}}, "additionalProperties": False,
        }
        session_data = {
            "type": "object", "properties": {"hr_spaces": projection}, "additionalProperties": False,
        }
        live["paths"]["/v1/session"] = {"get": {"responses": {"200": body(session_data)}}}
        composed = compose.Composer(live, previous).compose()
        schema = composed["components"]["schemas"]["GetSessionResponse"]
        self.assertNotIn("additionalProperties", schema)
        strict = schema["properties"]["hr_spaces"]
        self.assertIs(strict["additionalProperties"], False)
        for item, kind in zip(strict["properties"]["employee_space"]["oneOf"], ("linked", "limited", "none")):
            self.assertIs(item["additionalProperties"], False)
            self.assertEqual(item["properties"]["kind"]["enum"], [kind])
        self.assertEqual(composed["components"]["schemas"]["PostLeaveIdResponse"], {"type": "object"})
        self.assertEqual(compose.Composer(live, composed).compose(), composed)

    def test_composing_again_from_the_result_changes_nothing(self):
        live, _ = inputs()
        again = compose.Composer(live, self.document).compose()
        self.assertEqual(again["paths"], self.document["paths"])
        self.assertEqual(again["components"], self.document["components"])


if __name__ == "__main__":
    unittest.main()
