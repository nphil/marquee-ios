extension PlexMetadata {
    /// The scores Plex keeps with a title, each under the source its image names. Plex counts every score out
    /// of ten; Rotten Tomatoes' become percentages. A score whose source is not named is left out.
    public var scores: TitleScores {
        var scores = TitleScores()
        for (value, image, isAudience) in [(rating, ratingImage, false), (audienceRating, audienceRatingImage, true)] {
            guard let value, value > 0, let source = image?.prefix(while: { $0 != ":" }) else { continue }
            switch source {
            case "imdb": scores.imdb = value
            case "themoviedb": scores.tmdb = value
            case "rottentomatoes":
                let percent = Int((value * 10).rounded())
                if isAudience { scores.rottenAudience = percent } else { scores.rottenTomatoes = percent }
            default: break
            }
        }
        return scores
    }
}
