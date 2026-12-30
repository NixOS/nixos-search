module Maintainers exposing
    ( Maintainer
    , Team
    , decodeMaintainer
    , decodeTeam
    , viewMaintainers
    , viewTeams
    )

{-| The people and teams that maintain a package or a NixOS module.
-}

import Html exposing (Html, a, code, em, li, text, ul)
import Html.Attributes exposing (class, href)
import Html.Events exposing (onClick)
import Json.Decode


type alias Maintainer =
    { name : Maybe String
    , email : Maybe String
    , github : Maybe String
    }


type alias Team =
    { members : Maybe (List Maintainer)
    , scope : Maybe String
    , shortName : String
    , githubTeams : Maybe (List String)
    }


{-| List items for the maintainers, and for the actions on all of them.
-}
viewMaintainers : (String -> msg) -> List Maintainer -> List (Html msg)
viewMaintainers copyToClipboard maintainers =
    List.map (showMaintainer copyToClipboard) maintainers
        ++ mailtoAllMaintainers maintainers
        ++ linkAllMaintainers copyToClipboard maintainers


viewTeams : List Team -> List (Html msg)
viewTeams =
    List.map showTeam


showMaintainer : (String -> msg) -> Maintainer -> Html msg
showMaintainer copyToClipboard maintainer =
    let
        githubHandle =
            Maybe.map (String.append "@") maintainer.github

        name =
            Maybe.withDefault (Maybe.withDefault "Unknown" maintainer.github) maintainer.name

        nameHtml =
            case maintainer.github of
                Just github ->
                    a [ href ("https://github.com/" ++ github) ] [ text name ]

                Nothing ->
                    text name

        githubHtml =
            case githubHandle of
                Just handle ->
                    [ text " ("
                    , code [] [ text handle ]
                    , text ")"
                    ]

                Nothing ->
                    []

        emailHtml =
            case maintainer.email of
                Just email ->
                    [ text " <"
                    , a [ href ("mailto:" ++ email) ] [ text email ]
                    , text ">"
                    ]

                Nothing ->
                    []

        ( onClickAttr, _ ) =
            case githubHandle of
                Just handle ->
                    ( [ onClick (copyToClipboard handle) ], [] )

                Nothing ->
                    ( [], [] )
    in
    li (class "maintainer-list-item" :: onClickAttr) (nameHtml :: githubHtml ++ emailHtml)


linkAllMaintainers : (String -> msg) -> List Maintainer -> List (Html msg)
linkAllMaintainers copyToClipboard maintainers =
    let
        ghHandles =
            List.filterMap (\m -> Maybe.map (String.append "@") m.github) maintainers
    in
    optionals (not (List.isEmpty ghHandles))
        [ li [ class "maintainer-list-item", onClick (copyToClipboard (String.join " " ghHandles)) ]
            [ text "Copy all maintainers' GitHub handles" ]
        ]


showTeam : Team -> Html msg
showTeam team =
    let
        showTeamEntry githubTeam =
            [ text " "
            , a
                [ href (String.append "https://github.com/orgs/NixOS/teams/" githubTeam) ]
                [ text ("@NixOS/" ++ githubTeam) ]
            ]

        scope : List (Html msg)
        scope =
            case Maybe.withDefault "" team.scope of
                "" ->
                    []

                nonEmptyScope ->
                    [ ul [] [ li [] [ em [] [ text nonEmptyScope ] ] ] ]
    in
    li [] <|
        case Maybe.withDefault [] team.githubTeams of
            [] ->
                text team.shortName :: scope

            githubTeams ->
                text (team.shortName ++ ":")
                    :: List.concatMap showTeamEntry githubTeams
                    ++ scope


mailtoAllMaintainers : List Maintainer -> List (Html msg)
mailtoAllMaintainers maintainers =
    let
        maintainerMails =
            List.filterMap (\m -> m.email) maintainers
    in
    optionals (List.length maintainerMails > 1)
        [ li [ class "maintainer-list-item" ]
            [ a
                [ class "mail-all-maintainers", href ("mailto:" ++ String.join "," maintainerMails) ]
                [ text "✉️ Mail to all maintainers" ]
            ]
        ]


decodeMaintainer : Json.Decode.Decoder Maintainer
decodeMaintainer =
    Json.Decode.map3 Maintainer
        (Json.Decode.oneOf
            [ Json.Decode.field "name" (Json.Decode.map Just Json.Decode.string)
            , Json.Decode.field "email" (Json.Decode.map Just Json.Decode.string)
            , Json.Decode.field "github" (Json.Decode.map Just Json.Decode.string)
            , Json.Decode.succeed Nothing
            ]
        )
        (Json.Decode.field "email" (Json.Decode.nullable Json.Decode.string))
        (Json.Decode.field "github" (Json.Decode.nullable Json.Decode.string))


decodeTeam : Json.Decode.Decoder Team
decodeTeam =
    Json.Decode.map4 Team
        (Json.Decode.field "members" (Json.Decode.nullable (Json.Decode.list decodeMaintainer)))
        (Json.Decode.field "scope" (Json.Decode.nullable Json.Decode.string))
        (Json.Decode.field "shortName" Json.Decode.string)
        (Json.Decode.field "githubTeams" (Json.Decode.nullable (Json.Decode.list Json.Decode.string)))


optionals : Bool -> List a -> List a
optionals condition items =
    if condition then
        items

    else
        []
