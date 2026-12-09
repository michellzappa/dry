import siteCopy from "@/lib/site-copy.json";

/** The RSS feed the Worker serves from the live archive (worker/index.js buildFeedXml). */
export const FEED_PATH = "/feed.xml";

export const feedAlternateTypes = {
  "application/rss+xml": [{ url: FEED_PATH, title: siteCopy.siteName }],
};
