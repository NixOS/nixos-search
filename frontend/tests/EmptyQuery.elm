module EmptyQuery exposing (clearsResults)

import Expect
import RemoteData
import Route
import Search
import Test exposing (Test)


clearsResults : Test
clearsResults =
    Test.test "a page without a query does not keep the results of the page before it" <|
        \_ ->
            let
                channels =
                    [ { id = "unstable", status = Search.Rolling, jobset = "", branch = "nixos-unstable" } ]

                init query previous =
                    Search.init (Search.Options 0 "" "" "")
                        False
                        (Route.SearchArgs query Nothing Nothing Nothing Nothing Nothing Nothing Nothing Route.NixosOptions)
                        "unstable"
                        channels
                        previous
                        |> Tuple.first

                searched =
                    init (Just "firefox") Nothing

                result =
                    { hits = { total = { value = 1, relation = "eq" }, max_score = Nothing, hits = [] }
                    , aggregations = ()
                    }
            in
            (init Nothing (Just { searched | result = RemoteData.Success result })).result
                |> Expect.equal RemoteData.NotAsked
