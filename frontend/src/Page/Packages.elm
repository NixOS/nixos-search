module Page.Packages exposing
    ( Aggregations
    , DesktopEntry
    , LicenseExpression
    , Model
    , Msg(..)
    , ResultAggregations
    , ResultItemSource
    , ResultPackageHydra
    , ResultPackageHydraPath
    , ResultPackageLicense
    , ResultPackageMaintainer
    , ResultPackagePastVersion
    , ResultPackageProblem
    , ResultPackageTeam
    , Screenshot
    , decodeResultAggregations
    , decodeResultItemSource
    , init
    , makeRequest
    , makeRequestBody
    , packageIconFile
    , pastVersionCommand
    , toggleProblemKind
    , update
    , view
    , viewBuckets
    , viewSuccess
    )

import Browser.Dom
import Browser.Navigation
import Dict exposing (Dict)
import Html
    exposing
        ( Html
        , a
        , button
        , code
        , div
        , em
        , fieldset
        , h3
        , img
        , input
        , label
        , legend
        , li
        , p
        , pre
        , span
        , strong
        , text
        , ul
        )
import Html.Attributes
    exposing
        ( alt
        , attribute
        , autofocus
        , checked
        , class
        , classList
        , href
        , id
        , name
        , rel
        , src
        , target
        , title
        , type_
        )
import Html.Events exposing (on, onClick, preventDefaultOn, stopPropagationOn)
import Http exposing (Body)
import Json.Decode
import Json.Decode.Pipeline
import Json.Encode
import List.Extra
import Material.Icons as Icons
import Ports
import Regex
import Route exposing (SearchType)
import Search
    exposing
        ( Details
        , NixOSChannel
        , viewBucket
        )
import Search.Query
import Svg exposing (path, svg)
import Svg.Attributes as SA
import Task
import Url
import Utils



-- MODEL


type alias Model =
    Search.Model ResultItemSource ResultAggregations


type alias ResultItemSource =
    { attr_name : String
    , pname : String
    , pversion : String
    , outputs : List String
    , default_output : Maybe String
    , programs : List String
    , mainProgram : Maybe String
    , description : Maybe String
    , longDescription : Maybe String
    , licenses : List ResultPackageLicense
    , licenseExpression : Maybe LicenseExpression
    , maintainers : List ResultPackageMaintainer
    , teams : List ResultPackageTeam
    , platforms : List String
    , position : Maybe String
    , homepage : List String
    , system : String
    , hydra : Maybe (List ResultPackageHydra)
    , flakeName : Maybe String
    , flakeDescription : Maybe String
    , flakeUrl : Maybe ( String, String )
    , nixosModules : List String
    , desktopEntries : List DesktopEntry

    -- The file under `/icons` holding each entry's image, keyed by the name the
    -- entry's `icon` refers to.
    , desktopIcons : Dict String String
    , packageIcon : Maybe String

    -- The screenshots the package's AppStream metainfo points at.
    , screenshots : List Screenshot
    , depCount : Maybe Int
    , repologyRepos : Maybe Int
    , problems : List ResultPackageProblem
    , pastVersions : List ResultPackagePastVersion
    }


{-| A version that the package had in the past, with the last known nixpkgs
revision that has it.
-}
type alias ResultPackagePastVersion =
    { version : String
    , rev : String
    , date : String
    }


{-| An entry of the package's `meta.problems`. One package can have more
problems of the same kind.
-}
type alias ResultPackageProblem =
    { kind : String
    , message : Maybe String
    , urls : List String
    }


{-| A freedesktop.org desktop entry, as shipped by the package. `icon` names an
icon rather than holding one; look it up in `desktopIcons` for the file that
holds it.
-}
type alias DesktopEntry =
    { entryType : Maybe String
    , desktopName : Maybe String
    , genericName : Maybe String
    , comment : Maybe String
    , icon : Maybe String
    , mimeTypes : List String
    , categories : List String
    , noDisplay : Bool
    }


{-| One of the screenshots a package's AppStream metainfo names. `file` holds
the thumbnail shown in a result, and `largeFile` the copy a reader who opens it
gets; both name files under `/screenshots`, which the frontend build writes out
of the index. `url` is the image on the project's own hosting, at the size
upstream serves it, which is too large for an index to hold.
-}
type alias Screenshot =
    { url : String
    , caption : Maybe String
    , file : Maybe String
    , largeFile : Maybe String
    }


type alias ResultPackageLicense =
    { fullName : Maybe String
    , shortName : Maybe String
    , spdxId : Maybe String
    , url : Maybe String
    }


{-| Structured license expression tree mirroring the compound-license
operators introduced in NixOS/nixpkgs#468378. AND licenses must all be
satisfied; OR licenses offer a choice; WITH applies an exception; PLUS is
"or any later version".
-}
type LicenseExpression
    = LicenseLeaf
        { fullName : Maybe String
        , shortName : Maybe String
        , spdxId : Maybe String
        , url : Maybe String
        }
    | LicenseAnd (List LicenseExpression)
    | LicenseOr (List LicenseExpression)
    | LicenseWith LicenseExpression LicenseExpression
    | LicensePlus LicenseExpression


type alias ResultPackageMaintainer =
    { name : Maybe String
    , email : Maybe String
    , github : Maybe String
    }


type alias ResultPackageTeam =
    { members : Maybe (List ResultPackageMaintainer)
    , scope : Maybe String
    , shortName : String
    , githubTeams : Maybe (List String)
    }


type alias ResultPackageHydra =
    { build_id : Int
    , build_status : Int
    , platform : String
    , project : String
    , jobset : String
    , job : String
    , path : List ResultPackageHydraPath
    , drv_path : String
    }


type alias ResultPackageHydraPath =
    { output : String
    , path : String
    }


type alias ResultAggregations =
    { all : Aggregations
    , package_platforms : Search.Aggregation
    , package_attr_set : Search.Aggregation
    , package_maintainers_set : Search.Aggregation
    , package_teams_set : Search.Aggregation
    , package_license_set : Search.Aggregation
    , package_categories_set : Search.Aggregation
    , package_mime_types_set : Search.Aggregation
    , package_problem_kinds_set : Search.Aggregation
    }


type alias Aggregations =
    { doc_count : Int
    , package_platforms : Search.Aggregation
    , package_attr_set : Search.Aggregation
    , package_maintainers_set : Search.Aggregation
    , package_teams_set : Search.Aggregation
    , package_license_set : Search.Aggregation
    , package_categories_set : Search.Aggregation
    , package_mime_types_set : Search.Aggregation
    , package_problem_kinds_set : Search.Aggregation
    }


type alias Buckets =
    { packageSets : List String
    , licenses : List String
    , maintainers : List String
    , teams : List String
    , platforms : List String
    , categories : List String
    , mimeTypes : List String
    , problemKinds : List String
    }


emptyBuckets : Buckets
emptyBuckets =
    { packageSets = []
    , licenses = []
    , maintainers = []
    , teams = []
    , platforms = []
    , categories = []
    , mimeTypes = []
    , problemKinds = []
    }


initBuckets :
    Maybe String
    -> Buckets
initBuckets bucketsAsString =
    bucketsAsString
        |> Maybe.map (Json.Decode.decodeString decodeBuckets)
        |> Maybe.andThen Result.toMaybe
        |> Maybe.withDefault emptyBuckets


init :
    Search.Options
    -> Bool
    -> Route.SearchArgs
    -> String
    -> List NixOSChannel
    -> Bool
    -> Maybe Model
    -> ( Model, Cmd Msg )
init options preferStatic searchArgs defaultNixOSChannel nixosChannels includeChannelInUrl model =
    let
        searchArgsForPackages =
            { searchArgs | type_ = Just Route.PackageSearch }

        ( newModel, newCmd ) =
            Search.init options preferStatic searchArgsForPackages defaultNixOSChannel nixosChannels model

        finalModel =
            if includeChannelInUrl then
                { newModel | urlChannel = Just newModel.channel }

            else
                newModel
    in
    ( finalModel
    , Cmd.map SearchMsg newCmd
    )



-- UPDATE


type Msg
    = SearchMsg (Search.Msg ResultItemSource ResultAggregations)
    | CopyToClipboard String
    | ScrollScreenshots String Float
    | ShowScreenshot String Int
    | CloseScreenshot
    | NoOp


update :
    Browser.Navigation.Key
    -> Msg
    -> Model
    -> List NixOSChannel
    -> ( Model, Cmd Msg )
update navKey msg model nixosChannels =
    case msg of
        SearchMsg subMsg ->
            let
                ( newModel, newCmd ) =
                    Search.update
                        Route.Packages
                        navKey
                        subMsg
                        model
                        nixosChannels
            in
            ( newModel, Cmd.map SearchMsg newCmd )

        CopyToClipboard text_ ->
            ( model, Ports.copyToClipboard text_ )

        ScrollScreenshots rowId direction ->
            ( model, Ports.scrollRow { id = rowId, direction = direction } )

        ShowScreenshot itemId index ->
            ( { model | screenshotShown = Just ( itemId, index ) }
            , Ports.showModal screenshotLightboxId
            )

        CloseScreenshot ->
            ( { model | screenshotShown = Nothing }
            , case model.screenshotShown of
                -- The focus goes to the thumbnail of the screenshot that the
                -- lightbox showed last. `Browser.Dom.focus` waits for the next
                -- animation frame, thus the dialog that keeps the page inert
                -- is gone.
                Just ( itemId, index ) ->
                    Browser.Dom.focus (screenshotThumbnailId itemId index)
                        |> Task.attempt (\_ -> NoOp)

                Nothing ->
                    Cmd.none
            )

        NoOp ->
            ( model, Cmd.none )



-- VIEW


view :
    List NixOSChannel
    -> Dict String Int
    -> Model
    -> Html Msg
view nixosChannels docCounts model =
    Search.view { categoryName = "packages" }
        (Search.viewCountTitle "packages" (Dict.get "package" docCounts))
        nixosChannels
        model
        (viewSuccess model)
        viewBuckets
        SearchMsg
        []


viewBuckets :
    Maybe String
    -> Search.SearchResult ResultItemSource ResultAggregations
    -> List (Html Msg)
viewBuckets bucketsAsString result =
    let
        initialBuckets =
            initBuckets bucketsAsString

        selectedBucket =
            initialBuckets

        updateBucketsMsg mergeBuckets value =
            value
                |> mergeBuckets initialBuckets
                |> encodeBuckets
                |> Json.Encode.encode 0
                |> Search.BucketsChange
                |> SearchMsg

        createBucketsMsg isRadio getBucket mergeBuckets value =
            (if isRadio then
                if getBucket initialBuckets == [ value ] then
                    []

                else
                    [ value ]

             else
                Utils.toggleList (getBucket initialBuckets) value
            )
                |> updateBucketsMsg mergeBuckets

        sortBuckets items =
            items
                |> List.sortBy .doc_count
                |> List.reverse

        -- Keep `<kind>` next to `not <kind>`, whatever their counts are.
        sortProblemKindBuckets =
            List.sortBy
                (\bucket ->
                    if isNegatedProblemKind bucket.key then
                        ( problemKindComplement bucket.key, 1 )

                    else
                        ( bucket.key, 0 )
                )
    in
    []
        |> viewBucket
            Search.RadioInput
            "Package sets"
            Icons.grid_view
            (result.aggregations.package_attr_set.buckets |> sortBuckets)
            (createBucketsMsg True .packageSets (\s v -> { s | packageSets = v }))
            selectedBucket.packageSets
        |> viewBucket
            Search.CheckboxInput
            "Licenses"
            Icons.balance
            (result.aggregations.package_license_set.buckets |> sortBuckets)
            (createBucketsMsg False .licenses (\s v -> { s | licenses = v }))
            selectedBucket.licenses
        |> viewBucket
            Search.CheckboxInput
            "Maintainers"
            Icons.people
            (result.aggregations.package_maintainers_set.buckets |> sortBuckets)
            (createBucketsMsg False .maintainers (\s v -> { s | maintainers = v }))
            selectedBucket.maintainers
        |> viewBucket
            Search.CheckboxInput
            "Teams"
            Icons.groups
            (result.aggregations.package_teams_set.buckets |> sortBuckets)
            (createBucketsMsg False .teams (\s v -> { s | teams = v }))
            selectedBucket.teams
        |> viewBucket
            Search.CheckboxInput
            "Platforms"
            Icons.computer
            (result.aggregations.package_platforms.buckets |> sortBuckets)
            (createBucketsMsg False .platforms (\s v -> { s | platforms = v }))
            selectedBucket.platforms
        |> viewBucket
            Search.CheckboxInput
            "Categories"
            Icons.category
            (result.aggregations.package_categories_set.buckets |> sortBuckets)
            (createBucketsMsg False .categories (\s v -> { s | categories = v }))
            selectedBucket.categories
        |> viewBucket
            Search.CheckboxInput
            "File types"
            Icons.insert_drive_file
            (result.aggregations.package_mime_types_set.buckets |> sortBuckets)
            (createBucketsMsg False .mimeTypes (\s v -> { s | mimeTypes = v }))
            selectedBucket.mimeTypes
        |> viewBucket
            Search.CheckboxInput
            "Statuses"
            Icons.warning
            (result.aggregations.package_problem_kinds_set.buckets |> sortProblemKindBuckets)
            (toggleProblemKind selectedBucket.problemKinds
                >> updateBucketsMsg (\s v -> { s | problemKinds = v })
            )
            selectedBucket.problemKinds


isNegatedProblemKind : String -> Bool
isNegatedProblemKind =
    String.startsWith "not "


{-| The other half of a `package_problem_kinds_set` value: `broken` for
`not broken`, and the reverse.
-}
problemKindComplement : String -> String
problemKindComplement kind =
    if isNegatedProblemKind kind then
        String.dropLeft 4 kind

    else
        "not " ++ kind


{-| Toggle a value of the problems facet. The selected values must all be true
for one package, thus selecting a value clears its other half.
-}
toggleProblemKind : List String -> String -> List String
toggleProblemKind selected value =
    Utils.toggleList
        (List.filter ((/=) (problemKindComplement value)) selected)
        value


viewProblemLabel : ResultPackageProblem -> Html msg
viewProblemLabel problem =
    span
        [ class "badge package-problem-label"
        , class ("package-problem-" ++ problem.kind)
        , title (Maybe.withDefault "" problem.message)
        ]
        [ text problem.kind ]


viewProblem : ResultPackageProblem -> Html msg
viewProblem problem =
    li []
        [ viewProblemLabel problem
        , span [ class "package-problem-message" ]
            [ text (String.trim (Maybe.withDefault "" problem.message)) ]
        , if List.isEmpty problem.urls then
            text ""

          else
            ul []
                (List.map
                    (\url -> li [] [ a [ href url ] [ text url ] ])
                    problem.urls
                )
        ]


{-| A command that also works with revisions that have no `flake.nix`.
-}
pastVersionCommand : String -> String -> String
pastVersionCommand attrName rev =
    "nix-shell -I nixpkgs=https://github.com/NixOS/nixpkgs/archive/" ++ rev ++ ".tar.gz -p " ++ attrName


viewPastVersions : String -> List ResultPackagePastVersion -> Html Msg
viewPastVersions attrName pastVersions =
    if List.isEmpty pastVersions then
        text ""

    else
        Html.details [ class "package-past-versions" ]
            [ Html.summary [] [ text ("Past versions (" ++ String.fromInt (List.length pastVersions) ++ ")") ]
            , p [ class "alert alert-warning" ]
                [ strong [] [ text "Unsupported:" ]
                , text " nixpkgs does not maintain these versions. They can have security problems that will not be fixed. Use them only if you accept this risk."
                ]
            , div [ class "package-past-versions-list" ]
                [ Html.table [ class "table table-condensed" ]
                    [ Html.thead []
                        [ Html.tr []
                            [ Html.th [] [ text "Version" ]
                            , Html.th [] [ text "Last seen" ]
                            , Html.th [] [ text "Nixpkgs revision" ]
                            , Html.th [] [ text "nix-shell command" ]
                            ]
                        ]
                    , Html.tbody [] (List.map (viewPastVersion attrName) pastVersions)
                    ]
                ]
            , p []
                [ text "Source: "
                , a [ href "https://github.com/fzakaria/nixpkgs-multiverse", target "_blank" ] [ text "nixpkgs-multiverse" ]
                , text ", a third-party index of nixos-unstable."
                ]
            ]


viewPastVersion : String -> ResultPackagePastVersion -> Html Msg
viewPastVersion attrName { version, rev, date } =
    let
        command : String
        command =
            pastVersionCommand attrName rev
    in
    Html.tr []
        [ Html.td [] [ text version ]
        , Html.td [] [ text date ]
        , Html.td []
            [ a [ href ("https://github.com/NixOS/nixpkgs/tree/" ++ rev), target "_blank" ]
                [ code [] [ text (String.left 12 rev) ] ]
            ]
        , Html.td [] [ Utils.copyButton CopyToClipboard "btn btn-mini" command command ]
        ]


viewSuccess :
    Model
    -> List NixOSChannel
    -> String
    -> Details
    -> Maybe String
    -> List (Search.ResultItem ResultItemSource)
    -> Html Msg
viewSuccess model nixosChannels channel showUsageDetails show hits =
    let
        -- Only a page that shows an icon needs room for one in each result.
        showIconMargin =
            List.any (\hit -> packageIconFile model.saveData hit.source /= Nothing) hits
    in
    ul [ class "search-results-list" ]
        (List.map
            (viewResultItem model.saveData showIconMargin model.screenshotShown nixosChannels channel showUsageDetails show)
            hits
        )


{-| The desktop entries a result shows. `NoDisplay` entries exist to claim MIME
types or URL schemes and are kept out of application menus. They still feed the
category and file type facets, so a package remains findable by what it opens.
-}
displayedDesktopEntries : ResultItemSource -> List DesktopEntry
displayedDesktopEntries source =
    List.filter (\entry -> not entry.noDisplay) source.desktopEntries


{-| The file under `/icons` holding the image of a desktop entry, if there is
one to show. Icons are served as static files written by the frontend build,
one per image, named after its contents.
-}
desktopIconFile : Bool -> ResultItemSource -> DesktopEntry -> Maybe String
desktopIconFile saveData source entry =
    if saveData then
        Nothing

    else
        entry.icon
            |> Maybe.andThen (\iconName -> Dict.get iconName source.desktopIcons)


{-| Use the first displayed entry with an icon. Only packages with no entries
at all can use a package icon, so hidden entries stay hidden.
-}
packageIconFile : Bool -> ResultItemSource -> Maybe String
packageIconFile saveData source =
    if saveData then
        Nothing

    else if List.isEmpty source.desktopEntries then
        source.packageIcon

    else
        displayedDesktopEntries source
            |> List.filterMap (desktopIconFile saveData source)
            |> List.head


{-| The id of the `<dialog>` that shows a screenshot. The page shows one at a
time.
-}
screenshotLightboxId : String
screenshotLightboxId =
    "screenshot-lightbox"


screenshotThumbnailId : String -> Int -> String
screenshotThumbnailId itemId index =
    "screenshot-" ++ itemId ++ "-" ++ String.fromInt index


{-| Send `message` on a click without a modifier key, in place of following the
link. A click with a modifier key follows the link.
-}
onPlainClick : msg -> Html.Attribute msg
onPlainClick message =
    preventDefaultOn "click"
        (Json.Decode.map4
            (\ctrl meta shift alt -> ctrl || meta || shift || alt)
            (Json.Decode.field "ctrlKey" Json.Decode.bool)
            (Json.Decode.field "metaKey" Json.Decode.bool)
            (Json.Decode.field "shiftKey" Json.Decode.bool)
            (Json.Decode.field "altKey" Json.Decode.bool)
            |> Json.Decode.andThen
                (\modified ->
                    if modified then
                        Json.Decode.fail "A click with a modifier key follows the link"

                    else
                        Json.Decode.succeed ( message, True )
                )
        )


{-| The cross on the button that closes the screenshot lightbox.
-}
closeSvg : Html msg
closeSvg =
    svg
        [ SA.width "16"
        , SA.height "16"
        , SA.viewBox "0 0 16 16"
        , SA.fill "none"
        , attribute "aria-hidden" "true"
        ]
        [ path
            [ SA.d "M3 3L13 13M13 3L3 13"
            , SA.stroke "currentColor"
            , SA.strokeWidth "2"
            , SA.strokeLinecap "round"
            ]
            []
        ]


{-| The arrow on a button that moves through the screenshots. It points
forward; a button that moves back turns it around.
-}
chevronSvg : Html msg
chevronSvg =
    svg
        [ SA.width "16"
        , SA.height "16"
        , SA.viewBox "0 0 16 16"
        , SA.fill "none"
        , attribute "aria-hidden" "true"
        ]
        [ path
            [ SA.d "M6 3L11 8L6 13"
            , SA.stroke "currentColor"
            , SA.strokeWidth "2"
            , SA.strokeLinecap "round"
            , SA.strokeLinejoin "round"
            ]
            []
        ]


{-| Render an install command or configuration snippet together with a
button that copies its plain-text form to the clipboard. The package name
inside the snippet is rendered in bold, so the exact text to copy is passed
separately from the displayed content.
-}
copyableCommand : String -> String -> List (Html Msg) -> Html Msg
copyableCommand preClass commandText content =
    Utils.copyable CopyToClipboard commandText (pre [ class preClass ] content)


viewResultItem :
    Bool
    -> Bool
    -> Maybe ( String, Int )
    -> List NixOSChannel
    -> String
    -> Details
    -> Maybe String
    -> Search.ResultItem ResultItemSource
    -> Html Msg
viewResultItem saveData showIconMargin screenshotShown nixosChannels channel showUsageDetails show item =
    let
        optionals b l =
            if b then
                l

            else
                []

        cleanRegex =
            Regex.fromString "^[0-9a-f]+\\.tar\\.gz\\/"
                |> Maybe.withDefault Regex.never

        cleanPosition =
            Regex.replace cleanRegex (\_ -> "")

        createGithubUrl branch value =
            let
                uri =
                    value
                        |> String.replace ":" "#L"
                        |> cleanPosition
            in
            "https://github.com/NixOS/nixpkgs/blob/" ++ branch ++ "/" ++ uri

        createShortDetailsItem title url =
            a
                [ href url
                , target "_blank"
                ]
                [ text title ]

        -- A file the last deploy did not write yet is simply not there; an
        -- `<img>` without alt text renders as nothing rather than as a broken
        -- image, so a card degrades to the one it showed before icons existed.
        viewIcon extraClass iconFile =
            case iconFile of
                Just file ->
                    -- Decorative: every entry is labelled in text beside it.
                    img
                        [ class extraClass
                        , src ("/icons/" ++ file)
                        , alt ""
                        , attribute "loading" "lazy"
                        ]
                        []

                Nothing ->
                    text ""

        displayedEntries =
            displayedDesktopEntries item.source

        packageIcon =
            viewIcon "package-icon" (packageIconFile saveData item.source)

        viewDesktopEntry entry =
            li []
                (span [ class "desktop-entry-name" ]
                    [ viewIcon "desktop-entry-icon" (desktopIconFile saveData item.source entry)
                    , text (Maybe.withDefault item.source.pname entry.desktopName)
                    ]
                    -- `GenericName` says what the application is where its name
                    -- does not, and `Comment` is the entry's own description,
                    -- which is often more concrete than the package's.
                    :: optionals (entry.genericName /= Nothing)
                        [ div [ class "desktop-entry-detail" ]
                            [ text (Maybe.withDefault "" entry.genericName) ]
                        ]
                    ++ optionals (entry.comment /= Nothing)
                        [ div [ class "desktop-entry-detail" ]
                            [ text (Maybe.withDefault "" entry.comment) ]
                        ]
                    ++ optionals (not (List.isEmpty entry.categories))
                        [ div [ class "desktop-entry-detail" ]
                            [ text ("Categories: " ++ String.join ", " entry.categories) ]
                        ]
                    ++ optionals (not (List.isEmpty entry.mimeTypes))
                        [ div [ class "desktop-entry-detail" ]
                            [ text ("Opens: " ++ String.join ", " entry.mimeTypes) ]
                        ]
                )

        desktopEntries =
            if List.isEmpty displayedEntries then
                text ""

            else
                div []
                    [ h3 [] [ text "Desktop Entries" ]
                    , ul [ class "desktop-entries" ]
                        (List.map viewDesktopEntry displayedEntries)
                    ]

        -- Screenshots are served as static files by the same build that writes
        -- the icons, thus one the last deploy did not write is simply not
        -- there. A screenshot with no thumbnail is left out: there is nothing
        -- to show for it.
        mirroredScreenshots =
            if saveData then
                []

            else
                List.filterMap
                    (\shot -> Maybe.map (Tuple.pair shot) shot.file)
                    item.source.screenshots

        screenshotCount =
            List.length mirroredScreenshots

        -- The lightbox shows the larger copy this index holds, and the image
        -- on the project's own hosting where it holds none.
        largeScreenshot shot =
            shot.largeFile
                |> Maybe.map (\large -> "/screenshots/" ++ large)
                |> Maybe.withDefault shot.url

        -- A plain click on a thumbnail opens the lightbox. A click with a
        -- modifier key or the middle button keeps the behavior of a link, and
        -- opens the larger copy in a new tab.
        viewScreenshot index ( shot, file ) =
            li []
                (a
                    [ href (largeScreenshot shot)
                    , target "_blank"
                    , id (screenshotThumbnailId item.id index)
                    , title (Maybe.withDefault "Show the larger copy" shot.caption)
                    , onPlainClick (ShowScreenshot item.id index)
                    ]
                    [ img
                        [ class "screenshot-image"
                        , src ("/screenshots/" ++ file)
                        , alt (Maybe.withDefault "" shot.caption)
                        , attribute "loading" "lazy"
                        ]
                        []
                    ]
                    :: optionals (shot.caption /= Nothing)
                        [ div [ class "screenshot-caption" ]
                            [ text (Maybe.withDefault "" shot.caption) ]
                        ]
                )

        -- The row scrolls, thus it gets a button at each end. A pointer can
        -- also drag the row and the tab key moves along it, but neither says
        -- so on the first look. One screenshot never scrolls, thus it keeps
        -- the row alone.
        scrollButton rowId direction buttonLabel =
            button
                [ type_ "button"
                , classList
                    [ ( "screenshots-scroll", True )
                    , ( "back", direction < 0 )
                    ]
                , title buttonLabel
                , attribute "aria-label" buttonLabel
                , attribute "aria-controls" rowId
                , onClick (ScrollScreenshots rowId direction)
                ]
                [ chevronSvg ]

        -- The lightbox goes around the screenshots of the result, thus the
        -- last screenshot is followed by the first.
        stepScreenshot index delta =
            ShowScreenshot item.id (modBy screenshotCount (index + delta))

        lightboxButton classes buttonLabel message icon =
            button
                [ type_ "button"
                , class classes
                , title buttonLabel
                , attribute "aria-label" buttonLabel
                , onClick message
                ]
                [ icon ]

        lightboxStepButton index delta buttonLabel =
            optionals (screenshotCount > 1)
                [ lightboxButton
                    (if delta < 0 then
                        "screenshot-lightbox-step back"

                     else
                        "screenshot-lightbox-step"
                    )
                    buttonLabel
                    (stepScreenshot index delta)
                    chevronSvg
                ]

        -- The arrow keys show the other screenshots. The Escape key closes
        -- the dialog through its `cancel` event. No key goes to the page
        -- behind the dialog, where the Enter, `j` and `k` keys move between
        -- the results.
        lightboxKey index =
            Json.Decode.field "key" Json.Decode.string
                |> Json.Decode.map
                    (\key ->
                        ( case ( key, screenshotCount > 1 ) of
                            ( "ArrowLeft", True ) ->
                                stepScreenshot index -1

                            ( "ArrowRight", True ) ->
                                stepScreenshot index 1

                            _ ->
                                NoOp
                        , True
                        )
                    )

        -- A click on the area around the image closes the dialog. The dialog
        -- fills the window, thus a click on the backdrop is a click on the
        -- dialog itself.
        lightboxClick =
            Json.Decode.oneOf
                [ Json.Decode.at [ "target", "className" ] Json.Decode.string
                , Json.Decode.succeed ""
                ]
                |> Json.Decode.map
                    (\classes ->
                        ( if
                            List.any
                                (\c -> List.member c [ "screenshot-lightbox", "screenshot-lightbox-stage" ])
                                (String.words classes)
                          then
                            CloseScreenshot

                          else
                            NoOp
                        , True
                        )
                    )

        -- A click on the image opens the image on the project's own hosting,
        -- at the size upstream serves it.
        viewLightbox index ( shot, _ ) =
            Html.node "dialog"
                [ id screenshotLightboxId
                , class "screenshot-lightbox"
                , attribute "aria-label" "Screenshots"
                , stopPropagationOn "click" lightboxClick
                , stopPropagationOn "keydown" (lightboxKey index)
                , preventDefaultOn "cancel" (Json.Decode.succeed ( CloseScreenshot, True ))
                , on "close" (Json.Decode.succeed CloseScreenshot)
                ]
                [ div [ class "screenshot-lightbox-bar" ]
                    [ span [ class "screenshot-lightbox-position" ]
                        [ text (String.fromInt (index + 1) ++ " / " ++ String.fromInt screenshotCount) ]
                    , a
                        [ href shot.url
                        , target "_blank"
                        , rel "noopener"
                        ]
                        [ text "Open the original" ]
                    , button
                        [ type_ "button"
                        , class "screenshot-lightbox-close"
                        , title "Close"
                        , attribute "aria-label" "Close"
                        , autofocus True
                        , onClick CloseScreenshot
                        ]
                        [ closeSvg ]
                    ]
                , div [ class "screenshot-lightbox-stage" ]
                    (lightboxStepButton index -1 "Show the previous screenshot"
                        ++ a
                            [ href shot.url
                            , target "_blank"
                            , rel "noopener"
                            , title "Open the original"
                            ]
                            [ img
                                [ class "screenshot-lightbox-image"
                                , src (largeScreenshot shot)
                                , alt (Maybe.withDefault "" shot.caption)
                                ]
                                []
                            ]
                        :: lightboxStepButton index 1 "Show the next screenshot"
                    )
                , case shot.caption of
                    Just caption ->
                        p [ class "screenshot-lightbox-caption" ] [ text caption ]

                    Nothing ->
                        text ""
                ]

        screenshots =
            if List.isEmpty mirroredScreenshots then
                text ""

            else
                let
                    rowId =
                        "screenshots-" ++ item.id

                    scrollable =
                        screenshotCount > 1

                    lightbox =
                        case screenshotShown of
                            Just ( shownId, index ) ->
                                if shownId == item.id then
                                    List.drop index mirroredScreenshots
                                        |> List.head
                                        |> Maybe.map (viewLightbox index)
                                        |> Maybe.withDefault (text "")

                                else
                                    text ""

                            Nothing ->
                                text ""
                in
                div []
                    [ h3 [] [ text "Screenshots" ]
                    , div [ class "screenshots-row" ]
                        (optionals scrollable
                            [ scrollButton rowId -1.0 "Show the previous screenshots" ]
                            ++ ul [ class "screenshots", id rowId ]
                                (List.indexedMap viewScreenshot mirroredScreenshots)
                            :: optionals scrollable
                                [ scrollButton rowId 1.0 "Show the next screenshots" ]
                        )
                    , lightbox
                    ]

        versionItems : List (Html Msg)
        versionItems =
            optionals (not (String.isEmpty item.source.pversion))
                [ li []
                    [ text "Version: "
                    , strong [] [ text item.source.pversion ]
                    ]
                ]

        outputItems : List (Html Msg)
        outputItems =
            let
                defaultOutput : List (Html Msg)
                defaultOutput =
                    item.source.default_output
                        |> Maybe.map (\d -> strong [] [ text d ])
                        |> Maybe.map List.singleton
                        |> Maybe.withDefault []

                otherOutputs : List (Html Msg)
                otherOutputs =
                    item.source.outputs
                        |> List.filter (\o -> Just o /= item.source.default_output)
                        |> List.sort
                        |> List.map (\o -> text o)
            in
            optionals (List.length item.source.outputs > 1)
                [ li []
                    [ text "Outputs: "
                    , inlineListCode (defaultOutput ++ otherOutputs)
                    ]
                ]

        homepageItems : List (Html Msg)
        homepageItems =
            item.source.homepage
                |> List.head
                |> Maybe.map
                    (\x ->
                        [ li [ trapClick ]
                            [ createShortDetailsItem "🌐 Homepage" x ]
                        ]
                    )
                |> Maybe.withDefault []

        licenseItems : List (Html Msg)
        licenseItems =
            case item.source.licenseExpression of
                Just expression ->
                    [ li [ class "package-license" ]
                        (text "License: "
                            :: renderLicenseExpression expression
                        )
                    ]

                Nothing ->
                    let
                        licenses : List (Html Msg)
                        licenses =
                            item.source.licenses
                                |> List.map renderLicenseLeaf
                    in
                    optionals (not (List.isEmpty licenses))
                        [ li []
                            [ text "License: "
                            , inlineListCode licenses
                            ]
                        ]

        shortPackageDetails =
            ul [ class "package-short-details" ]
                (li []
                    [ text "Name: "
                    , code [ class "package-name" ] [ text item.source.pname ]
                    ]
                    :: (versionItems
                            ++ outputItems
                            ++ homepageItems
                            ++ renderSource item nixosChannels channel trapClick createShortDetailsItem createGithubUrl
                            ++ licenseItems
                       )
                )

        showMaintainer maintainer =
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
                            ( [ onClick (CopyToClipboard handle) ], [] )

                        Nothing ->
                            ( [], [] )
            in
            li (class "maintainer-list-item" :: onClickAttr) (nameHtml :: githubHtml ++ emailHtml)

        linkAllMaintainers maintainers =
            let
                ghHandles =
                    List.filterMap (\m -> Maybe.map (String.append "@") m.github) maintainers
            in
            optionals (not (List.isEmpty ghHandles))
                [ li [ class "maintainer-list-item", onClick (CopyToClipboard (String.join " " ghHandles)) ]
                    [ text "Copy all maintainers' GitHub handles" ]
                ]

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

        showPlatform platform =
            case List.Extra.find (\x -> x.id == channel) nixosChannels of
                Just channelDetails ->
                    let
                        url =
                            "https://hydra.nixos.org/job/" ++ channelDetails.jobset ++ "/nixpkgs." ++ item.source.attr_name ++ "." ++ platform
                    in
                    li [] [ a [ href url ] [ text platform ] ]

                Nothing ->
                    li [] [ text platform ]

        maintainersTeamsAndPlatforms =
            div [ class "package-maintainers-platforms" ]
                [ div [ class "package-details-maintainers" ]
                    [ h3 [] [ text "Maintainers" ]
                    , if List.isEmpty item.source.maintainers then
                        p [] [ text "This package has no maintainers. If you find it useful, please consider becoming a maintainer!" ]

                      else
                        ul []
                            (List.map showMaintainer item.source.maintainers
                                ++ mailtoAllMaintainers item.source.maintainers
                                ++ linkAllMaintainers item.source.maintainers
                            )
                    ]
                , div []
                    (optionals (not (List.isEmpty item.source.teams))
                        [ h3 [] [ text "Teams" ]
                        , ul [] (List.map showTeam item.source.teams)
                        ]
                    )
                , div []
                    [ h3 [] [ text "Platforms" ]
                    , if List.isEmpty item.source.platforms then
                        p [] [ text "This package does not list its available platforms." ]

                      else
                        ul [] (List.map showPlatform (List.sort item.source.platforms))
                    ]
                ]

        programs =
            let
                sortedPrograms =
                    case item.source.mainProgram of
                        Just mp ->
                            mp :: (item.source.programs |> List.filter (\p -> p /= mp) |> List.sort)

                        Nothing ->
                            List.sort item.source.programs

                renderOne p =
                    if Just p == item.source.mainProgram then
                        strong [] [ text p ]

                    else
                        text p
            in
            div [ class "package-programs" ]
                [ h3 [] [ text "Programs provided" ]
                , if List.isEmpty sortedPrograms then
                    p [] [ text "This package provides no programs." ]

                  else if List.isEmpty item.source.programs then
                    let
                        mp =
                            Maybe.withDefault "" item.source.mainProgram
                    in
                    p []
                        [ p [] [ text "Only the main program of this package is known: " ]
                        , withCopyableCode "main-program" mp (renderOne mp)
                        ]

                  else
                    inlineListElementsCopyableCode
                        (\p ->
                            if Just p == item.source.mainProgram then
                                "main-program"

                            else
                                ""
                        )
                        identity
                        renderOne
                        sortedPrograms
                ]

        optionsLink =
            let
                searchLink heading label term url =
                    div []
                        [ h3 [] [ text heading ]
                        , p []
                            [ a [ href url ]
                                [ text label
                                , em [] [ text term ]
                                ]
                            ]
                        ]
            in
            case item.source.flakeUrl of
                Nothing ->
                    searchLink "NixOS options"
                        "Search NixOS options for "
                        item.source.attr_name
                        ("/options?channel=" ++ channel ++ "&query=" ++ item.source.attr_name)

                Just ( flakeRef, _ ) ->
                    let
                        term =
                            if item.source.attr_name == "default" && String.contains "/" flakeRef then
                                flakeRef
                                    |> String.split "/"
                                    |> List.filter (\segment -> not (String.isEmpty segment))
                                    |> List.reverse
                                    |> List.head
                                    |> Maybe.withDefault item.source.attr_name

                            else
                                item.source.attr_name
                    in
                    searchLink "Flake options"
                        "Search flake options for "
                        term
                        ("/flakes?type=options&query=" ++ term)

        popularity =
            let
                pluralize count singular plural =
                    String.fromInt count
                        ++ " "
                        ++ (if count == 1 then
                                singular

                            else
                                plural
                           )

                -- `package_dep_count` is absent both for packages without
                -- dependents and for packages not evaluated on x86_64-linux,
                -- thus do not show 0.
                depCountItem : Maybe (Html Msg)
                depCountItem =
                    item.source.depCount
                        |> Maybe.map viewDepCount

                viewDepCount : Int -> Html Msg
                viewDepCount count =
                    li []
                        [ span [ title "Number of packages in nixpkgs that use this package as a direct dependency, on x86_64-linux" ]
                            [ text (pluralize count "dependent" "dependents") ]
                        ]

                repologyItem : Maybe (Html Msg)
                repologyItem =
                    item.source.repologyRepos
                        |> Maybe.map viewRepologyCount

                repologyUrl : String
                repologyUrl =
                    "https://repology.org/tools/project-by?repo=nix_unstable&name_type=srcname&target_page=project_versions&name="
                        ++ Url.percentEncode item.source.attr_name

                viewRepologyCount : Int -> Html Msg
                viewRepologyCount count =
                    li []
                        [ span [ title "Number of package repositories that contain this project, as counted by Repology" ]
                            [ text (pluralize count "repository" "repositories") ]
                        , text " on "
                        , a
                            [ href repologyUrl
                            , target "_blank"
                            ]
                            [ text "Repology" ]
                        ]
            in
            case List.filterMap identity [ depCountItem, repologyItem ] of
                [] ->
                    text ""

                items ->
                    div [ class "package-popularity" ]
                        [ h3 [] [ text "Popularity" ]
                        , ul [] items
                        ]

        problems =
            case item.source.problems of
                [] ->
                    text ""

                items ->
                    div [ class "package-problems" ]
                        [ h3 [] [ text "Problems" ]
                        , ul [] (List.map viewProblem items)
                        ]

        longerPackageDetails =
            optionals (Just item.source.attr_name == show)
                [ div [ class "package-details", trapClick ]
                    [ div [ class "package-long-description" ]
                        (item.source.longDescription
                            |> Maybe.andThen Utils.showHtml
                            |> Maybe.withDefault []
                        )
                    , problems
                    , case item.source.flakeUrl of
                        Just ( flakeUrl, _ ) ->
                            viewFlakeUsage item.source.attr_name flakeUrl

                        Nothing ->
                            viewNixpkgsUsage item.source.attr_name showUsageDetails
                    , programs
                    , desktopEntries
                    , screenshots
                    , maintainersTeamsAndPlatforms
                    , if List.isEmpty item.source.nixosModules then
                        text ""

                      else
                        viewNixosModules channel item.source.nixosModules
                    , optionsLink
                    , popularity
                    , viewPastVersions item.source.attr_name item.source.pastVersions
                    ]
                ]

        toggle =
            SearchMsg (Search.ShowDetails item.source.attr_name)

        trapClick =
            Html.Attributes.map SearchMsg Search.trapClick

        isOpen =
            Just item.source.attr_name == show

        flakeOrNixpkgs =
            case ( item.source.flakeName, item.source.flakeUrl ) of
                -- its a flake
                ( Just _, Just ( flakeIdent, flakeUrl ) ) ->
                    [ a [ href flakeUrl ] [ text flakeIdent ]
                    , text "#"
                    , a
                        [ onClick toggle
                        , href ""
                        ]
                        [ text item.source.attr_name ]
                    ]

                _ ->
                    [ a
                        [ onClick toggle
                        , href ("#show=" ++ item.source.attr_name)
                        ]
                        [ text item.source.attr_name ]
                    ]
    in
    li
        [ class "package"

        -- The icon is in a margin to the left of the result, thus all lines
        -- of all results start in one column.
        , classList [ ( "opened", isOpen ), ( "with-icon-margin", showIconMargin ) ]
        , Search.elementId item.source.attr_name
        ]
        ([ span [ class "search-result-title" ]
            (packageIcon
                :: flakeOrNixpkgs
                ++ (item.source.problems
                        |> List.map .kind
                        |> List.Extra.unique
                        |> List.filterMap (\kind -> List.Extra.find (\problem -> problem.kind == kind) item.source.problems)
                        -- A space goes away at a line break, thus a label on a new line starts in the column of the name.
                        |> List.concatMap (\problem -> [ text " ", viewProblemLabel problem ])
                   )
            )
         , div [ class "package-description" ] [ text <| Maybe.withDefault "" item.source.description ]
         , shortPackageDetails
         , Search.showMoreButton toggle isOpen
         ]
            ++ longerPackageDetails
        )


viewFlakeUsage : String -> String -> Html Msg
viewFlakeUsage attrName flakeUrl =
    div [ class "package-usage" ]
        [ fieldset
            [ class "radio-group-tabs usage-radios" ]
            [ legend [ class "usage-title" ]
                [ text "Usage" ]
            , div [ class "radio-tabs-list" ]
                [ label
                    [ class "usage-radio active" ]
                    [ text "Install from flake"
                    , input
                        [ type_ "radio"
                        , name ("usage-method-" ++ attrName)
                        , checked True
                        ]
                        []
                    ]
                ]
            ]
        , div
            [ class "tab-content" ]
            [ copyableCommand "code-block shell-command"
                ("nix profile add " ++ flakeUrl ++ "#" ++ attrName)
                [ text "nix profile add "
                , strong [] [ text flakeUrl ]
                , text "#"
                , em [] [ text attrName ]
                ]
            ]
        ]


viewNixpkgsUsage : String -> Details -> Html Msg
viewNixpkgsUsage attrName showUsageDetails =
    let
        currentMethod : Details
        currentMethod =
            if showUsageDetails == Search.Unset then
                Search.ViaNixShell

            else
                showUsageDetails

        methods : List ( Details, String, Bool )
        methods =
            [ ( Search.ViaNixShell, "nix-shell", False )
            , ( Search.ViaNixOS, "NixOS Configuration", False )
            , ( Search.ViaNixProfile, "nix profile", False )
            , ( Search.ViaNixEnv, "nix-env", True )
            ]
    in
    div [ class "package-usage" ]
        [ fieldset
            [ class "radio-group-tabs usage-radios" ]
            [ legend [ class "usage-title" ]
                [ text "Usage" ]
            , div [ class "radio-tabs-list" ]
                (List.map (viewUsageMethod attrName currentMethod) methods)
            ]
        , div
            [ class "tab-content" ]
            (viewUsageInstructions attrName currentMethod)
        ]


viewUsageMethod : String -> Details -> ( Details, String, Bool ) -> Html Msg
viewUsageMethod attrName currentMethod ( method, labelText, isDeprecated ) =
    let
        isActive : Bool
        isActive =
            currentMethod == method
    in
    label
        [ classList
            [ ( "usage-radio", True )
            , ( "active", isActive )
            , ( "deprecated", isDeprecated )
            ]
        ]
        [ text labelText
        , input
            [ type_ "radio"
            , name ("usage-method-" ++ attrName)
            , checked isActive
            , onClick <| SearchMsg <| Search.ShowUsageDetails method
            ]
            []
        ]


viewUsageInstructions : String -> Details -> List (Html Msg)
viewUsageInstructions attrName currentMethod =
    case currentMethod of
        Search.ViaNixEnv ->
            [ p []
                [ strong [] [ text "Warning:" ]
                , text " Using "
                , code [] [ text "nix-env" ]
                , text """
                                                permanently modifies a local profile of installed packages.
                                                This must be updated and maintained by the user in the same
                                                way as with a traditional package manager, foregoing many
                                                of the benefits that make Nix uniquely powerful. Using
                                                """
                , code [] [ text "nix-shell" ]
                , text """
                                                or a NixOS configuration is recommended instead.
                                                """
                ]
            , p [] [ strong [] [ text "On NixOS:" ] ]
            , copyableCommand "code-block shell-command"
                ("nix-env -iA nixos." ++ attrName)
                [ text "nix-env -iA nixos."
                , strong [] [ text attrName ]
                ]
            , p [] []
            , p [] [ strong [] [ text "On Non NixOS:" ] ]
            , copyableCommand "code-block shell-command"
                ("# without flakes:\nnix-env -iA nixpkgs." ++ attrName ++ "\n# with flakes:\nnix profile add nixpkgs#" ++ attrName)
                [ text "# without flakes:\nnix-env -iA nixpkgs."
                , strong [] [ text attrName ]
                , text "\n# with flakes:\nnix profile add nixpkgs#"
                , strong [] [ text attrName ]
                ]
            ]

        Search.ViaNixOS ->
            [ p []
                [ text "Add the following Nix code to your NixOS Configuration, usually located in "
                , strong [] [ text "/etc/nixos/configuration.nix" ]
                ]
            , copyableCommand "code-block"
                ("  environment.systemPackages = [\n    pkgs." ++ attrName ++ "\n  ];")
                [ text <| "  environment.systemPackages = [\n    pkgs."
                , strong [] [ text attrName ]
                , text <| "\n  ];"
                ]
            ]

        Search.ViaNixProfile ->
            [ copyableCommand "code-block shell-command"
                ("nix profile add nixpkgs#" ++ attrName)
                [ text "nix profile add nixpkgs#"
                , strong [] [ text attrName ]
                ]
            ]

        _ ->
            [ p []
                [ text """
                                                A nix-shell will temporarily modify
                                                your $PATH environment variable.
                                                This can be used to try a piece of
                                                software before deciding to
                                                permanently install it.
                                              """
                ]
            , copyableCommand "code-block shell-command"
                ("nix-shell -p " ++ attrName)
                [ text "nix-shell -p "
                , strong [] [ text attrName ]
                ]
            ]


viewNixosModules : String -> List String -> Html msg
viewNixosModules channel nixosModules =
    div []
        [ h3 [] [ text "NixOS modules" ]
        , p [] [ text "These modules set up this package on NixOS." ]
        , ul [] (List.map (viewNixosModule channel) nixosModules)
        ]


viewNixosModule : String -> String -> Html msg
viewNixosModule channel nixosModule =
    li []
        [ a
            [ href ("/options?channel=" ++ channel ++ "&query=" ++ nixosModule) ]
            [ code [] [ text nixosModule ] ]
        ]


inlineListElementsCopyableCode : (a -> String) -> (a -> String) -> (a -> Html Msg) -> List a -> Html Msg
inlineListElementsCopyableCode toExtraClass toText toHtml items =
    baseInlineList "inline-list-elements" (\i -> i) (List.map (\item -> withCopyableCode (toExtraClass item) (toText item) (toHtml item)) items)


inlineListCode : List (Html msg) -> Html msg
inlineListCode =
    baseInlineList "inline-list" withCode


withCode : Html msg -> Html msg
withCode i =
    code [] [ i ]


withCopyableCode : String -> String -> Html Msg -> Html Msg
withCopyableCode extraClass content html =
    code
        [ onClick (CopyToClipboard content)
        , class ("clickable-code " ++ extraClass)
        , title "Click to copy"
        ]
        [ html ]


baseInlineList : String -> (Html msg -> Html msg) -> List (Html msg) -> Html msg
baseInlineList className wrapper items =
    ul [ class className ]
        (items
            |> List.map (\i -> li [] [ wrapper i ])
            |> List.intersperse (text " ")
        )


getLicenseDisplayAndTooltip :
    { a | fullName : Maybe String, shortName : Maybe String, spdxId : Maybe String }
    -> { display : String, tooltip : Maybe String }
getLicenseDisplayAndTooltip license =
    let
        display =
            case license.spdxId of
                Just spdxId ->
                    spdxId

                Nothing ->
                    case license.shortName of
                        Just shortName ->
                            shortName

                        Nothing ->
                            Maybe.withDefault "Unknown" license.fullName

        tooltip =
            case license.fullName of
                Just fullName ->
                    Just fullName

                Nothing ->
                    case license.shortName of
                        Just shortName ->
                            Just shortName

                        Nothing ->
                            license.spdxId
    in
    { display = display, tooltip = tooltip }


renderLicenseLeaf :
    { a | fullName : Maybe String, shortName : Maybe String, spdxId : Maybe String, url : Maybe String }
    -> Html Msg
renderLicenseLeaf license =
    let
        info =
            getLicenseDisplayAndTooltip license

        titleAttr =
            case info.tooltip of
                Just t ->
                    [ title t ]

                Nothing ->
                    []
    in
    case license.url of
        Just u ->
            a
                ([ href u
                 , target "_blank"
                 ]
                    ++ titleAttr
                )
                [ text info.display ]

        Nothing ->
            span titleAttr [ text info.display ]


renderLicenseExpression :
    LicenseExpression
    -> List (Html Msg)
renderLicenseExpression expr =
    case expr of
        LicenseLeaf leaf ->
            [ renderLicenseLeaf leaf ]

        LicenseAnd children ->
            renderJoined "AND" children

        LicenseOr children ->
            renderJoined "OR" children

        LicenseWith license exception ->
            renderChild license
                ++ [ text " ", span [ class "license-operator" ] [ text "WITH" ], text " " ]
                ++ renderChild exception

        LicensePlus license ->
            renderChild license ++ [ text "+" ]


renderJoined :
    String
    -> List LicenseExpression
    -> List (Html Msg)
renderJoined op children =
    let
        separator =
            [ text " ", span [ class "license-operator" ] [ text op ], text " " ]
    in
    children
        |> List.map renderChild
        |> List.intersperse separator
        |> List.concat


{-| Render a sub-expression, parenthesising compound children so the
precedence is unambiguous.
-}
renderChild :
    LicenseExpression
    -> List (Html Msg)
renderChild expr =
    let
        inner =
            renderLicenseExpression expr
    in
    case expr of
        LicenseLeaf _ ->
            inner

        LicensePlus _ ->
            inner

        _ ->
            text "(" :: inner ++ [ text ")" ]


renderSource :
    Search.ResultItem ResultItemSource
    -> List NixOSChannel
    -> String
    -> Html.Attribute Msg
    ->
        (String
         -> String
         -> Html Msg
        )
    ->
        (String
         -> String
         -> String
        )
    -> List (Html Msg)
renderSource item nixosChannels channel trapClick createShortDetailsItem createGithubUrl =
    let
        makeLink : String -> String -> List (Html Msg)
        makeLink text url =
            [ li [ trapClick ] [ createShortDetailsItem text url ] ]
    in
    case item.source.position of
        Just pos ->
            case List.Extra.find (\x -> x.id == channel) nixosChannels of
                Just channelDetails ->
                    makeLink "📦 Source" (createGithubUrl channelDetails.branch pos)

                Nothing ->
                    []

        Nothing ->
            case ( item.source.flakeName, item.source.flakeUrl ) of
                ( Just flakeName, Just ( _, flakeUrl ) ) ->
                    makeLink ("Flake: " ++ flakeName) flakeUrl

                _ ->
                    []



-- API


makeRequest :
    Search.Options
    -> List NixOSChannel
    -> SearchType
    -> String
    -> String
    -> Int
    -> Int
    -> Maybe String
    -> Search.Sort
    -> Cmd Msg
makeRequest options nixosChannels _ channel query from size maybeBuckets sort =
    Search.makeRequest
        (makeRequestBody query from size maybeBuckets sort)
        nixosChannels
        channel
        decodeResultItemSource
        decodeResultAggregations
        options
        Search.QueryResponse
        (Just "query-packages")
        |> Cmd.map SearchMsg


encodeRequestBody : String -> Int -> Int -> Maybe String -> Search.Sort -> Json.Encode.Value
encodeRequestBody query from size maybeBuckets sort =
    let
        currentBuckets =
            initBuckets maybeBuckets
    in
    Search.Query.packagesBody query
        from
        size
        sort
        [ ( "package_attr_set", currentBuckets.packageSets )
        , ( "package_license_set", currentBuckets.licenses )
        , ( "package_maintainers_set", currentBuckets.maintainers )
        , ( "package_teams_set", currentBuckets.teams )
        , ( "package_platforms", currentBuckets.platforms )
        , ( "package_categories_set", currentBuckets.categories )
        , ( "package_mime_types_set", currentBuckets.mimeTypes )
        , ( Search.Query.problemKindsField, currentBuckets.problemKinds )
        ]


makeRequestBody : String -> Int -> Int -> Maybe String -> Search.Sort -> Body
makeRequestBody query from size maybeBuckets sort =
    Http.jsonBody (encodeRequestBody query from size maybeBuckets sort)



-- JSON


encodeBuckets : Buckets -> Json.Encode.Value
encodeBuckets options =
    Json.Encode.object
        [ ( "package_attr_set", Json.Encode.list Json.Encode.string options.packageSets )
        , ( "package_license_set", Json.Encode.list Json.Encode.string options.licenses )
        , ( "package_maintainers_set", Json.Encode.list Json.Encode.string options.maintainers )
        , ( "package_teams_set", Json.Encode.list Json.Encode.string options.teams )
        , ( "package_platforms", Json.Encode.list Json.Encode.string options.platforms )
        , ( "package_categories_set", Json.Encode.list Json.Encode.string options.categories )
        , ( "package_mime_types_set", Json.Encode.list Json.Encode.string options.mimeTypes )
        , ( Search.Query.problemKindsField, Json.Encode.list Json.Encode.string options.problemKinds )
        ]


decodeBuckets : Json.Decode.Decoder Buckets
decodeBuckets =
    let
        -- Buckets travel in the URL, so a link made before a facet existed is
        -- missing its key. Decoding those as absent rather than as a failure
        -- keeps the rest of the link's selection.
        strings field =
            Json.Decode.Pipeline.optional field (Json.Decode.list Json.Decode.string) []
    in
    Json.Decode.succeed Buckets
        |> strings "package_attr_set"
        |> strings "package_license_set"
        |> strings "package_maintainers_set"
        |> strings "package_teams_set"
        |> strings "package_platforms"
        |> strings "package_categories_set"
        |> strings "package_mime_types_set"
        |> strings Search.Query.problemKindsField


decodeResultItemSource : Json.Decode.Decoder ResultItemSource
decodeResultItemSource =
    Json.Decode.succeed ResultItemSource
        |> Json.Decode.Pipeline.required "package_attr_name" Json.Decode.string
        |> Json.Decode.Pipeline.required "package_pname" Json.Decode.string
        |> Json.Decode.Pipeline.required "package_pversion" Json.Decode.string
        |> Json.Decode.Pipeline.required "package_outputs" (Json.Decode.list Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_default_output" (Json.Decode.nullable Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_programs" (Json.Decode.list Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_mainProgram" (Json.Decode.nullable Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_description" (Json.Decode.nullable Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_longDescription" (Json.Decode.nullable Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_license" (Json.Decode.list decodeResultPackageLicense)
        |> Json.Decode.Pipeline.optional "package_license_expression"
            (Json.Decode.nullable decodeLicenseExpression)
            Nothing
        |> Json.Decode.Pipeline.required "package_maintainers" (Json.Decode.list decodeResultPackageMaintainer)
        |> Json.Decode.Pipeline.required "package_teams" (Json.Decode.list decodeResultPackageTeam)
        |> Json.Decode.Pipeline.required "package_platforms" (Json.Decode.map filterPlatforms (Json.Decode.list Json.Decode.string))
        |> Json.Decode.Pipeline.required "package_position" (Json.Decode.nullable Json.Decode.string)
        |> Json.Decode.Pipeline.required "package_homepage" decodeHomepage
        |> Json.Decode.Pipeline.required "package_system" Json.Decode.string
        |> Json.Decode.Pipeline.required "package_hydra" (Json.Decode.nullable (Json.Decode.list decodeResultPackageHydra))
        |> Json.Decode.Pipeline.optional "flake_name" (Json.Decode.map Just Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "flake_description" (Json.Decode.map Just Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "flake_resolved" (Json.Decode.map Just decodeResolvedFlake) Nothing
        |> Json.Decode.Pipeline.optional "package_nixos_modules" (Json.Decode.list Json.Decode.string) []
        |> Json.Decode.Pipeline.optional "package_desktop_entries" (Json.Decode.list decodeDesktopEntry) []
        |> Json.Decode.Pipeline.optional "package_desktop_icons" (Json.Decode.dict Json.Decode.string) Dict.empty
        |> Json.Decode.Pipeline.optional "package_icon" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "package_screenshots" (Json.Decode.list decodeScreenshot) []
        |> Json.Decode.Pipeline.optional "package_dep_count" (Json.Decode.map Just Json.Decode.int) Nothing
        |> Json.Decode.Pipeline.optional "package_repology_repos" (Json.Decode.map Just Json.Decode.int) Nothing
        |> Json.Decode.Pipeline.optional "package_problems" (Json.Decode.list decodeResultPackageProblem) []
        |> Json.Decode.Pipeline.optional "package_past_versions" (Json.Decode.list decodeResultPackagePastVersion) []


decodeResultPackagePastVersion : Json.Decode.Decoder ResultPackagePastVersion
decodeResultPackagePastVersion =
    Json.Decode.map3 ResultPackagePastVersion
        (Json.Decode.field "version" Json.Decode.string)
        (Json.Decode.field "rev" Json.Decode.string)
        (Json.Decode.field "date" Json.Decode.string)


decodeResultPackageProblem : Json.Decode.Decoder ResultPackageProblem
decodeResultPackageProblem =
    Json.Decode.map3 ResultPackageProblem
        (Json.Decode.field "kind" Json.Decode.string)
        (Json.Decode.field "message" (Json.Decode.nullable Json.Decode.string))
        (Json.Decode.field "urls" (Json.Decode.list Json.Decode.string))


decodeDesktopEntry : Json.Decode.Decoder DesktopEntry
decodeDesktopEntry =
    Json.Decode.succeed DesktopEntry
        |> Json.Decode.Pipeline.optional "type" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "desktopName" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "genericName" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "comment" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "icon" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "mimeTypes" (Json.Decode.list Json.Decode.string) []
        |> Json.Decode.Pipeline.optional "categories" (Json.Decode.list Json.Decode.string) []
        |> Json.Decode.Pipeline.optional "noDisplay" Json.Decode.bool False


decodeScreenshot : Json.Decode.Decoder Screenshot
decodeScreenshot =
    Json.Decode.succeed Screenshot
        |> Json.Decode.Pipeline.required "url" Json.Decode.string
        |> Json.Decode.Pipeline.optional "caption" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "file" (Json.Decode.nullable Json.Decode.string) Nothing
        |> Json.Decode.Pipeline.optional "largeFile" (Json.Decode.nullable Json.Decode.string) Nothing


type alias ResolvedFlake =
    { type_ : String
    , owner : Maybe String
    , repo : Maybe String
    , url : Maybe String
    }


decodeResolvedFlake : Json.Decode.Decoder ( String, String )
decodeResolvedFlake =
    let
        resolved : Json.Decode.Decoder ResolvedFlake
        resolved =
            Json.Decode.succeed ResolvedFlake
                |> Json.Decode.Pipeline.required "type" Json.Decode.string
                |> Json.Decode.Pipeline.optional "owner" (Json.Decode.map Just Json.Decode.string) Nothing
                |> Json.Decode.Pipeline.optional "repo" (Json.Decode.map Just Json.Decode.string) Nothing
                |> Json.Decode.Pipeline.optional "url" (Json.Decode.map Just Json.Decode.string) Nothing
    in
    Json.Decode.map
        (\resolved_ ->
            let
                invalid : String
                invalid =
                    "INVALID FLAKE ORIGIN"
            in
            if resolved_.type_ == "git" then
                let
                    url : String
                    url =
                        Maybe.withDefault invalid resolved_.url
                in
                ( url, url )

            else
                case ( resolved_.owner, resolved_.repo ) of
                    ( Just owner, Just repo ) ->
                        let
                            repoPath : String
                            repoPath =
                                owner ++ "/" ++ repo
                        in
                        case resolved_.type_ of
                            "github" ->
                                ( "github:" ++ repoPath, "https://github.com/" ++ repoPath )

                            "gitlab" ->
                                ( "gitlab:" ++ repoPath, "https://gitlab.com/" ++ repoPath )

                            "sourcehut" ->
                                ( "sourcehut:" ++ repoPath, "https://sr.ht/" ++ repoPath )

                            _ ->
                                ( invalid, invalid )

                    _ ->
                        ( invalid, invalid )
        )
        resolved


filterPlatforms : List String -> List String
filterPlatforms =
    let
        flip : (a -> b -> c) -> b -> a -> c
        flip function argB argA =
            function argA argB
    in
    List.filter (flip List.member Search.Query.platforms)


decodeHomepage : Json.Decode.Decoder (List String)
decodeHomepage =
    Json.Decode.oneOf
        -- null becomes [] (empty list)
        [ Json.Decode.null []

        -- "foo" becomes ["foo"]
        , Json.Decode.map List.singleton Json.Decode.string

        -- arrays are decoded to list as expected
        , Json.Decode.list Json.Decode.string
        ]


decodeResultPackageLicense : Json.Decode.Decoder ResultPackageLicense
decodeResultPackageLicense =
    Json.Decode.map4 ResultPackageLicense
        (Json.Decode.oneOf [ Json.Decode.field "fullName" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
        (Json.Decode.oneOf [ Json.Decode.field "shortName" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
        (Json.Decode.oneOf [ Json.Decode.field "spdxId" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
        (Json.Decode.oneOf [ Json.Decode.field "url" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])


decodeLicenseExpression : Json.Decode.Decoder LicenseExpression
decodeLicenseExpression =
    let
        recurse =
            Json.Decode.lazy (\_ -> decodeLicenseExpression)
    in
    Json.Decode.field "kind" Json.Decode.string
        |> Json.Decode.andThen
            (\kind ->
                case kind of
                    "leaf" ->
                        Json.Decode.map4
                            (\f s idx u -> LicenseLeaf { fullName = f, shortName = s, spdxId = idx, url = u })
                            (Json.Decode.oneOf [ Json.Decode.field "fullName" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                            (Json.Decode.oneOf [ Json.Decode.field "shortName" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                            (Json.Decode.oneOf [ Json.Decode.field "spdxId" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                            (Json.Decode.oneOf [ Json.Decode.field "url" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])

                    "and" ->
                        Json.Decode.map LicenseAnd
                            (Json.Decode.field "licenses" (Json.Decode.list recurse))

                    "or" ->
                        Json.Decode.map LicenseOr
                            (Json.Decode.field "licenses" (Json.Decode.list recurse))

                    "with" ->
                        Json.Decode.map2 LicenseWith
                            (Json.Decode.field "license" recurse)
                            (Json.Decode.field "exception" recurse)

                    "plus" ->
                        Json.Decode.map LicensePlus
                            (Json.Decode.field "license" recurse)

                    other ->
                        Json.Decode.fail ("Unknown license expression kind: " ++ other)
            )


decodeResultPackageMaintainer : Json.Decode.Decoder ResultPackageMaintainer
decodeResultPackageMaintainer =
    Json.Decode.map3 ResultPackageMaintainer
        (Json.Decode.oneOf
            [ Json.Decode.field "name" (Json.Decode.map Just Json.Decode.string)
            , Json.Decode.field "email" (Json.Decode.map Just Json.Decode.string)
            , Json.Decode.field "github" (Json.Decode.map Just Json.Decode.string)
            , Json.Decode.succeed Nothing
            ]
        )
        (Json.Decode.field "email" (Json.Decode.nullable Json.Decode.string))
        (Json.Decode.field "github" (Json.Decode.nullable Json.Decode.string))


decodeResultPackageTeam : Json.Decode.Decoder ResultPackageTeam
decodeResultPackageTeam =
    Json.Decode.map4 ResultPackageTeam
        (Json.Decode.field "members" (Json.Decode.nullable (Json.Decode.list decodeResultPackageMaintainer)))
        (Json.Decode.field "scope" (Json.Decode.nullable Json.Decode.string))
        (Json.Decode.field "shortName" Json.Decode.string)
        (Json.Decode.field "githubTeams" (Json.Decode.nullable (Json.Decode.list Json.Decode.string)))


decodeResultPackageHydra : Json.Decode.Decoder ResultPackageHydra
decodeResultPackageHydra =
    Json.Decode.succeed ResultPackageHydra
        |> Json.Decode.Pipeline.required "build_id" Json.Decode.int
        |> Json.Decode.Pipeline.required "build_status" Json.Decode.int
        |> Json.Decode.Pipeline.required "platform" Json.Decode.string
        |> Json.Decode.Pipeline.required "project" Json.Decode.string
        |> Json.Decode.Pipeline.required "jobset" Json.Decode.string
        |> Json.Decode.Pipeline.required "job" Json.Decode.string
        |> Json.Decode.Pipeline.required "path" (Json.Decode.list decodeResultPackageHydraPath)
        |> Json.Decode.Pipeline.required "drv_path" Json.Decode.string


decodeResultPackageHydraPath : Json.Decode.Decoder ResultPackageHydraPath
decodeResultPackageHydraPath =
    Json.Decode.map2 ResultPackageHydraPath
        (Json.Decode.field "output" Json.Decode.string)
        (Json.Decode.field "path" Json.Decode.string)


decodeResultAggregations : Json.Decode.Decoder ResultAggregations
decodeResultAggregations =
    let
        -- Each facet is counted inside a `filter` aggregation of the same
        -- name, see `Search.Query.toAggregations`.
        filtered field =
            Json.Decode.Pipeline.requiredAt [ field, field ] Search.decodeAggregation
    in
    Json.Decode.succeed ResultAggregations
        |> Json.Decode.Pipeline.required "all" decodeAggregations
        |> filtered "package_platforms"
        |> filtered "package_attr_set"
        |> filtered "package_maintainers_set"
        |> filtered "package_teams_set"
        |> filtered "package_license_set"
        |> filtered "package_categories_set"
        |> filtered "package_mime_types_set"
        |> filtered Search.Query.problemKindsField


decodeAggregations : Json.Decode.Decoder Aggregations
decodeAggregations =
    let
        facet field =
            Json.Decode.Pipeline.required field Search.decodeAggregation
    in
    Json.Decode.succeed Aggregations
        |> Json.Decode.Pipeline.required "doc_count" Json.Decode.int
        |> facet "package_platforms"
        |> facet "package_attr_set"
        |> facet "package_maintainers_set"
        |> facet "package_teams_set"
        |> facet "package_license_set"
        |> facet "package_categories_set"
        |> facet "package_mime_types_set"
        |> facet Search.Query.problemKindsField
