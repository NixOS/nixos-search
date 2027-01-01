module ModuleEntry exposing (decoding)

import Expect
import Json.Decode as D
import Page.Options exposing (decodeResultItemSource)
import Test exposing (Test)


{-| The `_source` of an option, with more fields.
-}
source : String -> String
source fields =
    """{ "type": "option", "option_name": "services.foo", "option_type": null""" ++ fields ++ " }"


decoding : Test
decoding =
    Test.describe "decodeResultItemSource"
        [ Test.test "reads the metadata of a module" <|
            \_ ->
                source """, "option_manual_id": "foo"
                  , "option_maintainers": [ { "name": "Jane", "email": null, "github": "jane" } ]
                  , "option_teams": [ { "members": [], "scope": null, "shortName": "Foo", "githubTeams": [ "foo" ] } ]"""
                    |> D.decodeString decodeResultItemSource
                    |> Result.map
                        (\s ->
                            ( s.manualId
                            , List.map .github s.maintainers
                            , List.map .shortName s.teams
                            )
                        )
                    |> Expect.equal (Ok ( Just "foo", [ Just "jane" ], [ "Foo" ] ))
        , Test.test "accepts an option without this metadata" <|
            \_ ->
                source ""
                    |> D.decodeString decodeResultItemSource
                    |> Result.map (\s -> ( s.manualId, s.maintainers, s.teams ))
                    |> Expect.equal (Ok ( Nothing, [], [] ))
        ]
