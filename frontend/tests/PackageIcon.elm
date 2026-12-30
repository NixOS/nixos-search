module PackageIcon exposing (suite)

import Expect
import Json.Decode as Decode
import Page.Packages exposing (decodeResultItemSource, packageIconFile)
import Test exposing (Test, describe, test)


headingIcon : Bool -> String -> Result Decode.Error (Maybe String)
headingIcon saveData fields =
    Decode.decodeString decodeResultItemSource
        ("""{
            "package_attr_name": "steam", "package_pname": "steam", "package_pversion": "1",
            "package_outputs": [], "package_default_output": null, "package_programs": [],
            "package_mainProgram": null, "package_description": null, "package_longDescription": null,
            "package_license": [], "package_maintainers": [], "package_teams": [],
            "package_platforms": [], "package_position": null, "package_homepage": null,
            "package_system": "x86_64-linux", "package_hydra": null,
            """
            ++ fields
            ++ "}"
        )
        |> Result.map (packageIconFile saveData)


suite : Test
suite =
    let
        fallback =
            """ "package_icon": "fallback.svg" """
    in
    describe "package heading icon"
        [ test "shows a package icon without desktop entries" <|
            \_ ->
                headingIcon False fallback |> Expect.equal (Ok (Just "fallback.svg"))
        , test "respects save-data" <|
            \_ ->
                headingIcon True fallback |> Expect.equal (Ok Nothing)
        , test "accepts an older index without a package icon" <|
            \_ ->
                headingIcon False """ "package_desktop_entries": []""" |> Expect.equal (Ok Nothing)
        , test "does not fall back when all entries are hidden" <|
            \_ ->
                headingIcon False (fallback ++ """, "package_desktop_entries": [{"noDisplay": true}]""")
                    |> Expect.equal (Ok Nothing)
        , test "prefers the visible desktop icon" <|
            \_ ->
                headingIcon False
                    (fallback ++ """, "package_desktop_entries": [{"icon": "app"}], "package_desktop_icons": {"app": "native.png"}""")
                    |> Expect.equal (Ok (Just "native.png"))
        ]
