module EmptyResults exposing (issueLinks)

import Expect
import Html
import Html.Attributes exposing (href)
import RemoteData
import Route
import Search
import Test exposing (Test)
import Test.Html.Query as Query
import Test.Html.Selector exposing (attribute, class, tag)


emptyResults : String -> Route.OptionSource -> Query.Single ()
emptyResults category source =
    let
        args =
            Route.SearchArgs (Just "missing") Nothing Nothing Nothing Nothing Nothing Nothing Nothing source

        ( model, _ ) =
            Search.init (Search.Options 0 "" "" "") False args "unstable" [] Nothing

        result =
            { hits = { total = { value = 0, relation = "eq" }, max_score = Nothing, hits = [] }
            , aggregations = ()
            }
    in
    Search.viewResult []
        (always ())
        category
        { model | result = RemoteData.Success result }
        (\_ _ _ _ _ -> Html.text "")
        (\_ _ -> [])
        []
        |> Query.fromHtml
        |> Query.find [ class "search-no-results" ]


issueLinks : Test
issueLinks =
    let
        issueLink repo =
            attribute (href ("https://github.com/" ++ repo ++ "/issues?q=missing"))

        noIssues category source =
            Test.test (category ++ " with source=" ++ Route.optionSourceId source) <|
                \_ ->
                    emptyResults category source
                        |> Expect.all
                            [ Query.has [ tag "h2" ]
                            , Query.hasNot [ issueLink "NixOS/nixpkgs" ]
                            , Query.hasNot [ issueLink "nix-community/home-manager" ]
                            , Query.hasNot [ issueLink "nix-darwin/nix-darwin" ]
                            ]

        hasIssues category source repo =
            Test.test (category ++ " links to " ++ repo ++ " issues") <|
                \_ ->
                    emptyResults category source
                        |> Query.has [ issueLink repo ]
    in
    Test.describe "Issue links in empty search results"
        [ noIssues "3rd-party flake packages" Route.NixosOptions
        , noIssues "3rd-party flake options" Route.NixosOptions
        , noIssues "3rd-party flake packages" Route.HomeManagerOptionSource
        , noIssues "3rd-party flake options" Route.HomeManagerOptionSource
        , noIssues "3rd-party flake packages" Route.DarwinOptionSource
        , noIssues "3rd-party flake options" Route.DarwinOptionSource
        , hasIssues "packages" Route.NixosOptions "NixOS/nixpkgs"
        , hasIssues "options" Route.NixosOptions "NixOS/nixpkgs"
        , hasIssues "options" Route.HomeManagerOptionSource "nix-community/home-manager"
        , hasIssues "options" Route.DarwinOptionSource "nix-darwin/nix-darwin"
        ]
