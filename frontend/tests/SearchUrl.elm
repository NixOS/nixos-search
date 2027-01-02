module SearchUrl exposing (searchUrl)

import Expect
import Page.Options
import Route exposing (SearchArgs)
import Search
import Test exposing (Test)


searchUrl : Test
searchUrl =
    let
        args : SearchArgs
        args =
            SearchArgs (Just "openssh") Nothing Nothing Nothing Nothing Nothing Nothing Nothing Route.NixosOptions

        url searchArgs =
            Page.Options.init (Search.Options 0 "" "" "")
                False
                searchArgs
                "unstable"
                [ { id = "unstable", status = Search.Rolling, jobset = "", branch = "nixos-unstable" } ]
                True
                Nothing
                |> Tuple.first
                |> Search.createUrl Route.Options

        same name searchArgs =
            Test.test name <|
                \_ ->
                    url searchArgs
                        |> Expect.equal (url args)
    in
    Test.describe "Two links to the same search give the same URL"
        [ same "with the default channel" { args | channel = Just "unstable" }
        , same "with the default page and order" { args | from = Just 0, size = Just 50, sort = Just "relevance" }
        , same "with the type of the page" { args | type_ = Just Route.OptionSearch }
        ]
