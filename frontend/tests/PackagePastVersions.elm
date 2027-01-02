module PackagePastVersions exposing (command, decode)

import Expect
import Json.Decode as D
import Json.Encode as E
import Page.Packages exposing (decodeResultItemSource, pastVersionCommand)
import Test exposing (Test)


{-| A package document with only the required fields, plus the given fields.
-}
document : List ( String, E.Value ) -> E.Value
document fields =
    E.object
        ([ ( "package_attr_name", E.string "hello" )
         , ( "package_pname", E.string "hello" )
         , ( "package_pversion", E.string "2.12.3" )
         , ( "package_outputs", E.list E.string [] )
         , ( "package_default_output", E.null )
         , ( "package_programs", E.list E.string [] )
         , ( "package_mainProgram", E.null )
         , ( "package_description", E.null )
         , ( "package_longDescription", E.null )
         , ( "package_license", E.list E.string [] )
         , ( "package_maintainers", E.list E.string [] )
         , ( "package_teams", E.list E.string [] )
         , ( "package_platforms", E.list E.string [] )
         , ( "package_position", E.null )
         , ( "package_homepage", E.list E.string [] )
         , ( "package_system", E.string "x86_64-linux" )
         , ( "package_hydra", E.null )
         ]
            ++ fields
        )


decode : Test
decode =
    Test.describe "package_past_versions"
        [ Test.test "is empty for an index without the field" <|
            \_ ->
                D.decodeValue decodeResultItemSource (document [])
                    |> Result.map .pastVersions
                    |> Expect.equal (Ok [])
        , Test.test "keeps the order of the index" <|
            \_ ->
                let
                    pastVersion : String -> E.Value
                    pastVersion version =
                        E.object
                            [ ( "version", E.string version )
                            , ( "rev", E.string "abc" )
                            , ( "date", E.string "2020-01-01" )
                            ]
                in
                document [ ( "package_past_versions", E.list pastVersion [ "2.12", "2.10" ] ) ]
                    |> D.decodeValue decodeResultItemSource
                    |> Result.map (.pastVersions >> List.map .version)
                    |> Expect.equal (Ok [ "2.12", "2.10" ])
        ]


command : Test
command =
    Test.test "the command pins nixpkgs to the revision" <|
        \_ ->
            pastVersionCommand "jetbrains.idea" "abc"
                |> Expect.equal "nix-shell -I nixpkgs=https://github.com/NixOS/nixpkgs/archive/abc.tar.gz -p jetbrains.idea"
